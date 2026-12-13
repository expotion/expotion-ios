import Foundation

/// One gate per recording. Only quiet microphone samples advance the silence window.
struct VoicePreviewGate {
    private(set) var revision = UUID()
    private var changedAt = ContinuousClock.now
    private var quietSince: ContinuousClock.Instant?
    private var lastSample: ContinuousClock.Instant?
    private var attempts: [ContinuousClock.Instant] = []
    private var sent: Set<String> = []

    mutating func textChanged(now: ContinuousClock.Instant = .now) {
        changedAt = now
        revision = UUID()
    }

    mutating func level(_ value: Float?, now: ContinuousClock.Instant = .now) {
        // LiveVoiceAudio maps -54...0 dBFS to 0...1. Treat levels above -42 dBFS as activity.
        guard let value, value <= 12.0 / 54.0 else {
            if quietSince != nil || value == nil { revision = UUID() }
            quietSince = nil
            lastSample = nil
            return
        }
        if let lastSample, now - lastSample > .milliseconds(350) {
            quietSince = nil
            revision = UUID()
        }
        if quietSince == nil { quietSince = now }
        lastSample = now
    }

    mutating func take(_ transcript: String, now: ContinuousClock.Instant = .now) -> String? {
        guard let quietSince, let lastSample, now - lastSample <= .milliseconds(350),
              lastSample - quietSince >= VoicePolicy.speechPause,
              now - changedAt >= VoicePolicy.speechPause else { return nil }
        attempts.removeAll { now - $0 >= .seconds(15) }
        guard attempts.count < 2,
              attempts.last.map({ now - $0 >= VoicePolicy.minimumPreviewInterval }) ?? true else { return nil }

        let draft = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = draft.lowercased().replacingOccurrences(of: #"(?<=\d),(?=\d)"#, with: ".", options: .regularExpression)
            .replacingOccurrences(of: #"[.,!?;:\s]+(?!\d)"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        guard !sent.contains(key), Self.isComplete(draft) else { return nil }
        sent.insert(key)
        attempts.append(now)
        return draft
    }

    private static func isComplete(_ text: String) -> Bool {
        let phrase = text.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        guard phrase.range(of: #"(?:\d|\b(?:и|с|со|в|на|из|без|или|ещ[её]|плюс|добавь|два|две|три|сто))$"#,
                           options: .regularExpression) == nil,
              let item = VoiceMeal.local(phrase).items.last,
              item.grams != nil || item.quantity != nil else { return false }
        return item.name.contains(where: { $0.isLetter })
    }
}
