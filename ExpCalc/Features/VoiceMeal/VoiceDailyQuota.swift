import Foundation

/// Local to this installation. The transport calls this once, after selecting a route.
/// The check and the write must run together even when two editors submit concurrently.
@MainActor
enum VoiceDailyQuota {
    private static let key = "expotion.voice.dailyUsage"

    static func consume() throws {
        let flags = RemoteFeatures.shared
        try consume(enabled: flags.voiceEnabled, limit: flags.voiceDailyLimit, now: .now, defaults: .standard)
    }

    static func consume(enabled: Bool, limit: Int, now: Date, defaults: UserDefaults) throws {
        try Task.checkCancellation()
        guard enabled else {
            throw APIError.failed(status: 403, message: L("Распознавание голоса временно отключено."))
        }
        guard limit > 0 else { return }
        let day = Calendar.current.startOfDay(for: now)
        let usage = defaults.dictionary(forKey: key)
        let count = usage?["day"] as? Date == day ? max(0, usage?["count"] as? Int ?? 0) : 0
        guard count < limit else {
            throw APIError.failed(status: 429, message: L("Дневной лимит распознавания исчерпан. Попробуйте завтра."))
        }
        // A lost response does not imply the server skipped the request.
        defaults.set(["day": day, "count": count + 1], forKey: key)
    }
}
