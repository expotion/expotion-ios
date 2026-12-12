import Foundation

extension DiaryCache {
    static func mergeGuest(guestID: String, userID: String, environment: String,
                           directory: URL = URL.applicationSupportDirectory) throws {
        guard guestID != userID, !guestID.isEmpty, !userID.isEmpty else { return }
        let guest = AccountStorage(userID: guestID, environment: environment)
        let account = AccountStorage(userID: userID, environment: environment)
        var updates: [(source: URL, target: URL, data: Data)] = []

        func read<Value: Decodable>(_ url: URL, as: Value.Type) throws -> [String: Value]? {
            do {
                return try JSONDecoder().decode([String: Value].self, from: Data(contentsOf: url))
            } catch CocoaError.fileReadNoSuchFile {
                return nil
            }
        }

        func prepare<Value: Codable>(_ prefix: String, _ type: Value.Type,
                                     combine: (Value, Value) -> Value) throws {
            let source = guest.file(prefix, in: directory)
            guard let incoming = try read(source, as: type) else { return }
            let target = account.file(prefix, in: directory)
            var saved = try read(target, as: type) ?? [:]
            saved.merge(incoming, uniquingKeysWith: combine)
            updates.append((source, target, try JSONEncoder().encode(saved)))
        }

        try prepare("meal-types", MealType.self) { existing, _ in existing }
        try prepare("product-servings", [ProductServing].self) { existing, incoming in
            var keys = Set(existing.map(\.key))
            return existing + incoming.filter { keys.insert($0.key).inserted }
        }
        // Validate both dictionaries before writing. Retain the sources until both writes succeed.
        for update in updates {
            try update.data.write(to: update.target, options: [.atomic, .completeFileProtection])
        }
        for update in updates {
            try FileManager.default.removeItem(at: update.source)
        }
    }
}
