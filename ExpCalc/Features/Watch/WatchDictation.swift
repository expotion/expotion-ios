import Foundation

/// A single, short-lived recording on the phone. WC replies never wait for the
/// model, network or diary writes. The watch asks for the result using the same ID.
@MainActor
final class WatchDictation {
    typealias Recognition = @MainActor (
        AsyncStream<[Float]>, @MainActor (String, String, Bool) -> Void
    ) async -> Void

    let id: UUID
    var workEnded: (() -> Void)?
    private var draft: WatchMealDraft?
    private var authorize: () throws -> Void
    private let changed: () -> Void
    private let initialMeal: WatchMeal
    private var bytesReceived = 0
    private var reply = WatchReply.listening(transcript: "")
    private var input: AsyncStream<[Float]>.Continuation?
    private var work: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private(set) var saving = false
    var completed: Bool {
        switch reply {
        case .failure, .cancelled, .saved: true
        default: false
        }
    }

    init(id: UUID, draft: WatchMealDraft, meal: WatchMeal,
         authorize: @escaping () throws -> Void, changed: @escaping () -> Void,
         recognize: @escaping Recognition = LiveSpeechRecognition.transcribe) {
        self.id = id
        self.draft = draft
        self.authorize = authorize
        self.changed = changed
        self.initialMeal = meal
        let (stream, continuation) = AsyncStream<[Float]>.makeStream()
        input = continuation
        work = Task { [weak self] in
            var final = ""
            await recognize(stream) { text, _, finished in
                if finished {
                    final = text.trimmingCharacters(in: .whitespacesAndNewlines)
                } else if let self, case .listening = self.reply {
                    self.reply = .listening(transcript: String(text.suffix(300)))
                }
            }
            guard let self, !Task.isCancelled else { return }
            guard !final.isEmpty, case .working = self.reply else {
                self.invalidate(.empty)
                return
            }
            do {
                try self.authorize()
                guard let draft = self.draft else { return }
                let foods = try await draft.parse(final)
                try Task.checkCancellation()
                try self.authorize()
                self.workEnded?()
                self.reply = .review(revision: 1, meal: self.initialMeal, rows: foods)
            } catch {
                if !Task.isCancelled { self.invalidate(error as? WatchIssue ?? .connection) }
            }
        }
        // Covers permission, dictation and transport delays without retaining an
        // abandoned audio stream indefinitely.
        expire(after: .seconds(100))
    }

    func handle(_ command: WatchCommand) -> WatchReply {
        if completed { return reply }
        do { try authorize() }
        catch {
            invalidate(error as? WatchIssue ?? .expired)
            return reply
        }
        switch command {
        case .today: return .failure(.expired)
        case .begin, .status: break
        case .cancel:
            if !saving { invalidate() }
        case let .audio(offset, bytes):
            guard case .listening = reply, let input else { return .failure(.expired) }
            guard offset == bytesReceived, !bytes.isEmpty, bytes.count.isMultiple(of: 2),
                  bytes.count <= WatchWire.packetBytes, bytes.count <= WatchWire.maxBytes - bytesReceived else {
                invalidate(.recording)
                return reply
            }
            // Both platforms are little endian. Avoid assuming Data is 16-bit aligned.
            let samples: [Float] = bytes.withUnsafeBytes { raw in
                stride(from: 0, to: raw.count, by: 2).map {
                    Float(raw.loadUnaligned(fromByteOffset: $0, as: Int16.self)) / 32768
                }
            }
            bytesReceived += bytes.count
            input.yield(samples)
        case let .finish(count):
            guard case .listening = reply else { return reply }
            guard count == bytesReceived, count >= WatchWire.minBytes else {
                invalidate(.empty)
                return reply
            }
            reply = .working
            input?.finish()
            input = nil
            expire(after: .seconds(300))
        case let .save(revision, meal, portions):
            // Only a freshly reviewed revision can start a write. Replayed
            // confirmations return the current result even after partial success.
            guard case .review(let expected, _, _) = reply, expected == revision else { return reply }
            reply = .working
            saving = true
            expire(after: .seconds(180))
            work = Task { [weak self] in
                guard let self, !Task.isCancelled else { return }
                defer { self.saving = false; self.workEnded?() }
                do {
                    try self.authorize()
                    guard let draft = self.draft else { return }
                    let foods = try await draft.save(meal: meal, portions: portions)
                    try Task.checkCancellation()
                    if foods.contains(where: \.saved) { self.changed() }
                    if !foods.isEmpty, foods.allSatisfy(\.saved) {
                        let calories = foods.reduce(0.0) { $0 + ($1.grams ?? 0) * ($1.kcalPer100 ?? 0) / 100 }
                        self.reply = .saved(calories: calories)
                        self.releaseDraft()
                    } else {
                        self.reply = .review(revision: revision + 1, meal: meal, rows: foods)
                    }
                } catch {
                    if !Task.isCancelled { self.invalidate(error as? WatchIssue ?? .save) }
                }
            }
        }
        return reply
    }

    private func expire(after duration: Duration) {
        expiry?.cancel()
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: duration) } catch { return }
            self?.invalidate(.expired)
        }
    }

    private func releaseDraft() {
        draft = nil
        authorize = { throw WatchIssue.expired }
    }

    func invalidate(_ issue: WatchIssue? = nil) {
        input?.finish()
        input = nil
        work?.cancel()
        work = nil
        expiry?.cancel()
        saving = false
        releaseDraft()
        workEnded?()
        workEnded = nil
        reply = issue.map(WatchReply.failure) ?? .cancelled
    }
}
