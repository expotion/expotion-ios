#if os(watchOS) || DEBUG
import Foundation
import Observation

// Also built into the iOS test host in Debug so the whole round trip can be
// exercised with a memory transport and deterministic microphone frames.
@MainActor
protocol WatchTransport {
    func send(_ request: WatchRequest) async throws -> WatchReply
}

@MainActor
protocol WatchRecordingSource {
    func start(onFrame: @escaping @MainActor @Sendable (Data, Float) -> Void,
               onFailure: @escaping @MainActor @Sendable () -> Void) async throws
    func stop()
}

enum WatchMicrophoneError: Error {
    case denied, unavailable
}

@MainActor @Observable
final class WatchVoiceModel {
    enum Phase: Equatable {
        case idle, connecting, recording, processing, review, saving, saved, failed
    }

    private(set) var phase = Phase.idle
    private(set) var today: WatchDay?
    private(set) var transcript = ""
    private(set) var levels = [Float]()
    private(set) var seconds = 0
    private(set) var waitingForPhone = false
    private(set) var rows = [WatchFood]()
    private(set) var issue: WatchIssue?
    private(set) var addedCalories = 0.0
    var meal = WatchMeal.lunch

    private let phone: any WatchTransport
    private let mic: any WatchRecordingSource
    private var id = UUID()
    private var revision = 0
    @ObservationIgnored private var request: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var pending = Data()
    @ObservationIgnored private var sent = 0
    @ObservationIgnored private var inBackground = false
    @ObservationIgnored private var recordingStart: ContinuousClock.Instant?
    @ObservationIgnored private var adjustedRows: Set<UUID> = []

    init(phone: any WatchTransport, mic: any WatchRecordingSource) {
        self.phone = phone
        self.mic = mic
    }

    var canSave: Bool {
        phase == .review && rows.contains(where: { !$0.saved }) && rows.allSatisfy {
            guard let grams = $0.grams else { return false }
            return grams.isFinite && (0.01...100_000).contains(grams) && ($0.saved || $0.kcalPer100 != nil)
        }
    }

    func activate() {
        inBackground = false
        if phase == .recording, let recordingStart,
           ContinuousClock.now >= recordingStart.advanced(by: .seconds(WatchWire.maxSeconds)) {
            stop()
        }
        refresh()
    }

    func phoneReached() {
        guard !inBackground, phase == .idle, today == nil, request == nil else { return }
        refresh()
    }

    func refresh() {
        guard phase == .idle else { return }
        request?.cancel()
        let key = id
        request = Task {
            defer { if !Task.isCancelled, id == key { request = nil } }
            // On a simultaneous cold launch the phone can answer before its diary
            // has loaded. Retry briefly while this screen is still visible.
            for delay in [0, 1000, 3000] {
                if delay > 0 {
                    do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                }
                guard !Task.isCancelled, id == key, phase == .idle else { return }
                let result = try? await phone.send(.init(id: key, command: .today))
                guard !Task.isCancelled, id == key, phase == .idle else { return }
                if case .today(let day) = result { today = day } else { today = nil }
                if today != nil { return }
            }
        }
    }

    func start() {
        guard !inBackground, phase == .idle || phase == .failed else { return }
        reset()
        phase = .connecting
        let key = id
        request = Task { [self] in
            do {
                let reply = try await phone.send(.init(id: key, command: .begin))
                guard key == id, !Task.isCancelled else { return }
                if case .failure(let issue) = reply { return fail(issue) }
                guard case .listening = reply else { return fail(.connection) }
                try await mic.start { [weak self] data, level in
                    guard let self, self.id == key else { return }
                    self.receive(data, level: level)
                } onFailure: { [weak self] in
                    guard let self, self.id == key,
                          self.phase == .connecting || self.phase == .recording else { return }
                    // Siri or a phone call can take the microphone. Preserve the
                    // portion already spoken, but never start a second capture.
                    if self.phase == .recording, self.sent + self.pending.count >= WatchWire.minBytes {
                        self.stop()
                    } else {
                        self.fail(.recording)
                    }
                }
                guard key == id, !Task.isCancelled else { return }
                request = nil
                phase = .recording
                let started = ContinuousClock.now
                recordingStart = started
                timer = Task {
                    for elapsed in 1...WatchWire.maxSeconds {
                        do { try await Task.sleep(until: started.advanced(by: .seconds(elapsed)), clock: .continuous) }
                        catch { return }
                        guard id == key, phase == .recording else { return }
                        seconds = elapsed
                    }
                    stop()
                }
            } catch {
                guard key == id, !Task.isCancelled else { return }
                if let error = error as? WatchMicrophoneError {
                    fail(error == .denied ? .microphone : .recording)
                } else {
                    fail(.phone)
                }
            }
        }
    }

    private func receive(_ data: Data, level: Float) {
        guard phase == .recording else { return }
        levels = Array(levels.suffix(27)) + [level]
        pending.append(data.prefix(WatchWire.maxBytes - sent - pending.count))
        if sent + pending.count >= WatchWire.maxBytes {
            stop()
        } else if pending.count >= WatchWire.bytesPerSecond / 2 {
            drain()
        }
    }

    func stop() {
        guard phase == .recording else { return }
        mic.stop()
        timer?.cancel()
        guard sent + pending.count >= WatchWire.minBytes else { return fail(.empty) }
        phase = .processing
        drain()
    }

    // A single sender preserves PCM order. Backpressure is bounded by the recording
    // duration. Stop drains the final short packet before requesting recognition.
    private func drain() {
        guard request == nil else { return }
        let key = id
        request = Task {
            do {
                while pending.count >= WatchWire.bytesPerSecond / 2 || (phase == .processing && !pending.isEmpty) {
                    let bytes = Data(pending.prefix(WatchWire.packetBytes))
                    let reply = try await deliver(bytes, at: sent, key: key)
                    guard id == key, !Task.isCancelled else { return }
                    guard case .listening(let text) = reply else { return accept(reply) }
                    sent += bytes.count
                    pending.removeFirst(bytes.count)
                    transcript = text
                }
                if phase == .recording { request = nil; return }
                try await exchange(.finish(byteCount: sent), key: key)
            } catch {
                guard key == id, !Task.isCancelled else { return }
                // After all frames were acknowledged the phone may already have the
                // result. Keep the ID and byte count, never replay the recording.
                fail(phase == .processing && pending.isEmpty ? .pendingReview : .phone)
            }
        }
    }

    // When the display sleeps WCSession may briefly stop accepting interactive
    // messages. Freeze the in-flight packet while the microphone keeps appending
    // to the bounded RAM buffer. Never queue a recording on disk.
    private func deliver(_ bytes: Data, at offset: Int, key: UUID) async throws -> WatchReply {
        let packet = WatchRequest(id: key, command: .audio(offset: offset, bytes: bytes))
        let deadline = (recordingStart ?? .now).advanced(by: .seconds(WatchWire.maxSeconds + 35))
        var foregroundFailures = 0
        defer { if id == key { waitingForPhone = false } }
        while id == key, !Task.isCancelled {
            do {
                return try await phone.send(packet)
            } catch {
                try Task.checkCancellation()
                guard key == id, ContinuousClock.now < deadline else { throw error }
                if phase == .processing && !inBackground {
                    foregroundFailures += 1
                    guard foregroundFailures < 3 else { throw error }
                }
                waitingForPhone = true
                try await Task.sleep(for: .milliseconds(500))
            }
        }
        throw CancellationError()
    }

    func search(rowID: UUID, query: String) async throws -> [WatchChoice] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (WatchWire.minimumQueryLength...WatchWire.maximumQueryLength).contains(text.count) else { return [] }
        let current = rows.first(where: { $0.id == rowID })?.choiceID
        let reply = try await lookup(.search(revision: revision, rowID: rowID, query: text, keeping: current), for: rowID)
        guard case let .choices(choices) = reply else { throw WatchIssue.connection }
        return choices
    }

    func details(rowID: UUID, choiceID: UUID?) async throws -> WatchChoice {
        let reply = try await lookup(.details(revision: revision, rowID: rowID, choiceID: choiceID), for: rowID)
        guard case let .details(choice) = reply, choiceID == nil || choiceID == choice.id else {
            throw WatchIssue.connection
        }
        return choice
    }

    private func lookup(_ command: WatchCommand, for rowID: UUID) async throws -> WatchReply {
        let key = id, expected = revision
        func isCurrent() -> Bool {
            id == key && phase == .review && revision == expected && rows.contains { $0.id == rowID && !$0.saved }
        }
        try Task.checkCancellation()
        guard isCurrent() else { throw CancellationError() }
        let reply = try await phone.send(.init(id: key, command: command))
        try Task.checkCancellation()
        guard isCurrent() else { throw CancellationError() }
        if case let .failure(reason) = reply {
            if reason == .expired || reason == .consent || reason == .disabled { fail(reason) }
            throw reason
        }
        return reply
    }

    func editedWeight(for row: WatchFood) -> Double? {
        adjustedRows.contains(row.id) ? row.grams : nil
    }

    func apply(_ choice: WatchChoice, grams: Double, for id: UUID, query: String? = nil,
               weightWasEdited: Bool = true) {
        guard phase == .review, (0.01...100_000).contains(grams),
              choice.kcalPer100.isFinite, choice.kcalPer100 >= 0,
              let i = rows.firstIndex(where: { $0.id == id && !$0.saved }) else { return }
        let previous = rows[i]
        if weightWasEdited { adjustedRows.insert(id) } else { adjustedRows.remove(id) }
        rows[i] = WatchFood(id: id, name: choice.name, grams: grams, kcalPer100: choice.kcalPer100,
                            saved: false, choiceID: choice.id, query: query ?? previous.query ?? previous.name)
    }

    func setWeight(_ grams: Double, for id: UUID) {
        guard phase == .review, grams.isFinite, (0.01...100_000).contains(grams),
              let i = rows.firstIndex(where: { $0.id == id && !$0.saved }) else { return }
        rows[i].grams = grams
        adjustedRows.insert(id)
    }

    func remove(_ id: UUID) {
        guard phase == .review, rows.filter({ !$0.saved }).count > 1 else { return }
        rows.removeAll { $0.id == id && !$0.saved }
        adjustedRows.remove(id)
    }

    func save() {
        guard canSave else { return }
        let portions = rows.compactMap { row in
            row.grams.map { WatchPortion(id: row.id, grams: $0, choiceID: row.choiceID) }
        }
        confirm(.save(revision: revision, meal: meal, portions: portions))
    }

    private func confirm(_ command: WatchCommand) {
        phase = .saving
        issue = nil
        let key = id
        request = Task {
            do {
                try await exchange(command, key: key)
            } catch {
                // A missing response does not imply the meal wasn't written.
                if key == id && !Task.isCancelled { fail(.unknownSave) }
            }
        }
    }

    private func exchange(_ command: WatchCommand, key: UUID) async throws {
        var next = command
        let deadline = ContinuousClock.now.advanced(by: .seconds(80))
        while !Task.isCancelled, key == id {
            let reply = try await phone.send(.init(id: key, command: next))
            guard key == id, !Task.isCancelled else { return }
            if case .working = reply {
                guard ContinuousClock.now < deadline else { throw WatchIssue.connection }
                next = .status
                try await Task.sleep(for: .milliseconds(500))
            } else {
                accept(reply)
                return
            }
        }
    }

    private func accept(_ reply: WatchReply) {
        switch reply {
        case let .review(rev, choice, items):
            issue = phase == .saving ? .save : nil
            // The original save might never have reached the phone. A status
            // reply with an unchanged revision must not undo the watch edits.
            if rev != revision {
                revision = rev
                // The phone retains the original transcript for a partial save.
                // Keep the user's revised search only for the same selected food.
                rows = items.map { item in
                    guard let choice = item.choiceID,
                          let previous = rows.first(where: { $0.id == item.id && $0.choiceID == choice })
                    else { return item }
                    var refreshed = item
                    refreshed.query = previous.query ?? item.query
                    return refreshed
                }
                adjustedRows.formIntersection(rows.lazy.filter { !$0.saved }.map(\.id))
                meal = choice
            }
            phase = .review
        case let .saved(calories):
            phase = .saved
            addedCalories = calories
            adjustedRows.removeAll()
            today = nil
            rows = []
            transcript = ""
        case let .failure(reason):
            if phase == .saving && reason == .expired {
                fail(.checkDiary)
            } else {
                fail(phase == .saving && reason == .phone ? .unknownSave : reason)
            }
        default:
            fail(.connection)
        }
    }

    func retry() {
        guard phase == .failed else { return }
        if issue == .checkDiary { return }
        if issue == .pendingReview {
            // Finish is idempotent on the phone, even if the first reply went missing.
            phase = .processing
            issue = nil
            request = nil
            drain()
        } else if issue == .unknownSave {
            confirm(.status)
        } else {
            start()
        }
    }

    func cancel() {
        guard phase != .saving else { return }
        reset()
        phase = .idle
        refresh()
    }

    func background() {
        inBackground = true
        if phase == .idle {
            request?.cancel()
            request = nil
        }
        // An explicitly started audio session can keep recording wrist-down.
        // Permission and connection alone must never start a background microphone.
        if phase == .connecting {
            reset()
            phase = .idle
        }
        today = nil
    }

    private func fail(_ reason: WatchIssue) {
        if reason != .unknownSave && reason != .pendingReview { reset() }
        issue = reason
        phase = .failed
    }

    private func reset() {
        let old = id
        id = UUID()
        timer?.cancel()
        request?.cancel()
        request = nil
        mic.stop()
        if (phase != .idle && phase != .saved && phase != .failed) || issue == .pendingReview {
            Task { [phone] in _ = try? await phone.send(.init(id: old, command: .cancel)) }
        }
        pending = Data()
        sent = 0
        seconds = 0
        recordingStart = nil
        adjustedRows.removeAll()
        waitingForPhone = false
        revision = 0
        issue = nil
        rows = []
        transcript = ""
        levels = []
        addedCalories = 0
    }
}
#endif
