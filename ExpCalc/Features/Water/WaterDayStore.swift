import Foundation

/// Shared with guest migration and widget snapshots. Keys must stay compatible with installed versions.
struct WaterKeys {
    private let prefix: String
    init(userID: String?) {
        prefix = AppEnvironment.key("expcalc.water.\(userID ?? "local")")
    }

    var goal: String { "\(prefix).goal" }
    var entriesPrefix: String { "\(prefix).entries." }
    func entries(dayKey: String) -> String { entriesPrefix + dayKey }
}

enum WaterVolume {
    static let defaultGoal = 2_000
    static let validRange = 1...99_999

    static func parse(_ text: String) -> Int? {
        guard let value = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)),
              validRange.contains(value) else { return nil }
        return value
    }
}

struct WaterEntry: Codable, Identifiable {
    var id = UUID()
    let milliliters: Int
    let hour: Int
    let minute: Int

    var timeLabel: String {
        String(format: "%02d:%02d", hour, minute)
    }

    var minutesSinceMidnight: Int { hour * 60 + minute }
}

struct WaterDaySummary {
    let entries: [WaterEntry]
    let total: Int
    let goal: Int
    var fraction: Double { goal > 0 ? Double(total) / Double(goal) : 0 }

    init(data: Data, goal: Int, isHidden: (UUID) -> Bool) {
        let saved = (try? JSONDecoder().decode([WaterEntry].self, from: data)) ?? []
        entries = saved.filter { !isHidden($0.id) }
        total = entries.reduce(0) { $0 + $1.milliliters }
        self.goal = goal
    }

    var newestFirst: [WaterEntry] {
        entries.reversed().sorted { $0.minutesSinceMidnight > $1.minutesSinceMidnight }
    }
}

/// Read the latest value for every change. A deferred undo commit may follow another drink.
@MainActor
struct WaterDayStore {
    enum InputError: Error { case invalidEntry }

    let entriesKey: String
    let goalKey: String
    let defaults: UserDefaults

    init(day: Date, userID: String?, defaults: UserDefaults = .standard) {
        let keys = WaterKeys(userID: userID)
        entriesKey = keys.entries(dayKey: DiaryDay.key(day))
        goalKey = keys.goal
        self.defaults = defaults
    }

    nonisolated static func entries(forKey key: String, defaults: UserDefaults) throws -> [WaterEntry] {
        guard let value = defaults.object(forKey: key) else { return [] }
        guard let data = value as? Data else { throw CocoaError(.coderReadCorrupt) }
        return try JSONDecoder().decode([WaterEntry].self, from: data)
    }

    func add(milliliters: Int, at time: Date) throws {
        let components = Calendar.current.dateComponents([.hour, .minute], from: time)
        guard WaterVolume.validRange.contains(milliliters),
              let hour = components.hour, let minute = components.minute else { throw InputError.invalidEntry }
        var entries = try Self.entries(forKey: entriesKey, defaults: defaults)
        entries.append(WaterEntry(milliliters: milliliters, hour: hour, minute: minute))
        defaults.set(try JSONEncoder().encode(entries), forKey: entriesKey)
    }

    @discardableResult
    func remove(id: UUID) throws -> Bool {
        var entries = try Self.entries(forKey: entriesKey, defaults: defaults)
        guard entries.contains(where: { $0.id == id }) else { return false }
        entries.removeAll { $0.id == id }
        defaults.set(try JSONEncoder().encode(entries), forKey: entriesKey)
        return true
    }
}
