import Foundation
import Observation

private struct TrainingDecision: Codable, Sendable {
    var accepted = false
    var revoking = false
    var revision = 0
    var id: UUID?
    var epoch = UUID()

    static func key(_ scope: String) -> String {
        "expotion.training." + VoiceTrainingConsent.current + "." + scope
    }

    static func read(_ scope: String, _ defaults: UserDefaults) -> Self? {
        defaults.data(forKey: key(scope)).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
    }
}

@Observable @MainActor
final class TrainingDelivery {
    private let scope: String
    private let defaults: UserDefaults
    private let remote: VoiceMealRemote
    private let outbox: TrainingOutbox
    private var decision: TrainingDecision
    private(set) var busy = false
    private(set) var errorMessage: String?
    private var rerun = false

    init(scope: String, defaults: UserDefaults, remote: VoiceMealRemote, root: URL? = nil) {
        self.scope = scope
        self.defaults = defaults
        self.remote = VoiceMealRemote(http: HTTPClient(transport: remote.http.transport, connection: nil, replaying: false))
        outbox = TrainingOutbox(scope: scope, root: root)
        decision = TrainingDecision.read(scope, defaults) ?? TrainingDecision()
    }

    nonisolated static func consentID(scope: String) -> UUID? {
        guard let saved = TrainingDecision.read(scope, .standard), saved.accepted else { return nil }
        return saved.id
    }

    static func erase(scope: String, defaults: UserDefaults) {
        defaults.removeObject(forKey: TrainingDecision.key(scope))
        try? TrainingOutbox(scope: scope).clear()
    }

    private var current: Bool {
        TrainingDecision.read(scope, defaults)?.epoch == decision.epoch
    }
    var allowed: Bool { decision.accepted && current }
    var consentEpoch: UUID? { allowed ? decision.epoch : nil }
    var needsSync: Bool { allowed || decision.revoking }

    private func persist() {
        defaults.set(try? JSONEncoder().encode(decision), forKey: TrainingDecision.key(scope))
    }

    private func reset(revoking: Bool = false, revision: Int = 0) {
        decision = TrainingDecision(revoking: revoking, revision: revision)
        persist()
        try? outbox.clear()
    }

    func decide(_ enabled: Bool) async -> Bool {
        guard !scope.isEmpty else { return false }
        if !enabled {
            reset(revoking: true, revision: decision.revision)
        } else {
            if decision.revoking {
                await sync()
                guard !decision.revoking else { return false }
            }
            if allowed { return true }
            do { try outbox.clear() } catch { return false }
            decision.accepted = true
            decision.epoch = UUID()
            persist()
        }
        await sync()
        return allowed == enabled
    }

    func enqueue(_ value: TrainingExample) {
        guard let epoch = consentEpoch, value.consentEpoch == nil || value.consentEpoch == epoch,
              !value.items.isEmpty, !value.transcript.isEmpty else { return }
        var sample = value
        sample.consentEpoch = epoch
        sample.generation = UUID()
        do { try outbox.save(sample) }
        catch { errorMessage = L("Не удалось сохранить пример на устройстве.") }
    }

    func sync() async {
        let limit = 30
        guard !scope.isEmpty else { return }
        if busy { rerun = true; return }
        busy = true
        defer {
            busy = false
            if rerun {
                rerun = false
                Task { await self.sync() }
            }
        }
        errorMessage = nil
        let epoch = decision.epoch
        let initial = TrainingDecision.read(scope, defaults)?.epoch
        func valid() -> Bool {
            !Task.isCancelled && decision.epoch == epoch &&
                TrainingDecision.read(scope, defaults)?.epoch == initial
        }
        guard (initial == nil ? !decision.accepted : initial == epoch) else { return }
        do {
            if decision.revoking {
                guard current else { return }
                // A locked or damaged outbox must not block server-side revocation.
                try? outbox.clear()
                let revision = try await remote.revokeTraining(revision: decision.revision)
                if valid() { reset(revision: revision) }
                return
            }
            let samples = try outbox.pending().filter { sample in
                guard sample.consentEpoch == epoch else {
                    // Old files can survive a failed purge. Never reassign their consent.
                    try? outbox.removeIfUnchanged(sample)
                    return false
                }
                return true
            }
            var status = try await remote.trainingStatus()
            guard valid() else { return }
            guard status.version == VoiceTrainingConsent.current else { reset(); return }
            if let id = decision.id, id != status.consentId {
                reset(revision: status.revision)
                return
            }
            if decision.accepted, decision.id == nil, status.consentId != nil,
               status.revision != decision.revision {
                // Consent was withdrawn and granted again while this device was offline.
                reset(revision: status.revision)
                return
            }
            if decision.accepted && decision.id == nil && status.consentId == nil {
                guard decision.revision == status.revision else {
                    reset(revision: status.revision)
                    return
                }
                guard status.available else { return }
                status = try await remote.trainingStatus(grant: decision.revision)
                guard valid(), status.version == VoiceTrainingConsent.current else { return }
            }
            guard let id = status.consentId, status.enabled || !status.available else {
                reset(revision: status.revision)
                return
            }
            decision.id = id
            decision.revision = status.revision
            decision.accepted = true
            persist()
            guard status.available, status.enabled, initial != nil else { return }
            for sample in samples.prefix(limit) {
                guard valid(), allowed else { return }
                do { try await remote.deliver(sample, consentID: id) }
                catch APIError.failed(409, "conflict") {
                    // The request ID belongs to another payload. Keep the remaining samples.
                }
                catch APIError.failed(let status, _) where [400, 413, 422].contains(status) {
                    // Permanent validation failure for this example only.
                }
                guard valid() else { return }
                try outbox.removeIfUnchanged(sample)
            }
            if samples.count > limit { rerun = true }
        } catch APIError.failed(409, _) {
            if valid() {
                let wasActive = decision.accepted || decision.revoking
                reset()
                rerun = wasActive
            }
        } catch {
            if valid(), decision.revoking {
                errorMessage = L("Сбор остановлен. Отзыв отправится при подключении к серверу.")
            }
        }
    }
}
