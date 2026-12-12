import Foundation

enum GuestWater {
    static func merge(guestID: String, userID: String, defaults: UserDefaults = .standard) throws {
        guard guestID != userID, !guestID.isEmpty, !userID.isEmpty else { return }
        let source = "expcalc.water.\(guestID)"
        let target = "expcalc.water.\(userID)"
        let prefix = "\(source).entries."
        let keys = defaults.dictionaryRepresentation().keys.filter {
            $0.hasPrefix(prefix) && DiaryDay.date(String($0.dropFirst(prefix.count))) != nil
        }

        // Validate every affected day before changing either diary.
        var updates: [String: Data] = [:]
        for key in keys {
            let destination = target + String(key.dropFirst(source.count))
            let guest = try entries(key, defaults: defaults)
            var account = try entries(destination, defaults: defaults)
            var ids = Set(account.map(\.id))
            let additions = guest.filter { ids.insert($0.id).inserted }
            if !additions.isEmpty {
                account.append(contentsOf: additions)
                updates[destination] = try JSONEncoder().encode(account)
            }
        }

        let goal = defaults.object(forKey: "\(source).goal")
        if let goal, !(goal is Int) { throw CocoaError(.coderReadCorrupt) }

        // Copy first. A retry after interruption skips previously transferred UUIDs.
        for (key, data) in updates {
            defaults.set(data, forKey: key)
        }
        if let goal, defaults.object(forKey: "\(target).goal") == nil {
            defaults.set(goal, forKey: "\(target).goal")
        }
        for key in keys { defaults.removeObject(forKey: key) }
        defaults.removeObject(forKey: "\(source).goal")
    }

    private static func entries(_ key: String, defaults: UserDefaults) throws -> [WaterEntry] {
        guard let value = defaults.object(forKey: key) else { return [] }
        guard let data = value as? Data else { throw CocoaError(.coderReadCorrupt) }
        return try JSONDecoder().decode([WaterEntry].self, from: data)
    }
}
