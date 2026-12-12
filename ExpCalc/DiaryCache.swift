import Foundation
import CryptoKit

/// One instance per signed-in tracker.
/// The diary and widgets share in-flight reads, never a persistent network response.
actor DiaryCache {
    private struct Day: Codable {
        var entries: [Entry]?
        var goals: Goals?
    }

    private struct Store: Codable {
        var days: [String: Day] = [:]
        var current: Goals?
    }

    private let file: URL?
    // Older servers omit mealType. Keep the user's choices outside the rolling 14-day cache.
    private let assignmentsFile: URL?
    private var assignments: [String: MealType] = [:]
    private(set) var supportsMealTypes: Bool?
    private let servingsFile: URL?
    private var localServings: [String: [ProductServing]] = [:]
    private var store = Store()
    private var loaded = false
    private var retired = false
    private var meals: [String: Task<[Entry], Error>] = [:]
    private var targets: [String: Task<GoalSnapshot, Error>] = [:]

    init(userID: String?, environment: String, directory: URL = URL.cachesDirectory) {
        guard let userID, !userID.isEmpty else {
            file = nil
            assignmentsFile = nil
            servingsFile = nil
            return
        }
        let key = Self.storageKey(userID, environment)
        assignmentsFile = URL.applicationSupportDirectory.appending(path: "meal-types-v1-\(key).json")
        servingsFile = URL.applicationSupportDirectory.appending(path: "product-servings-v1-\(key).json")
        file = directory.appending(path: "diary-v1-\(key).json")
    }

    private static func storageKey(_ userID: String, _ environment: String) -> String {
        SHA256.hash(data: Data("\(environment):\(userID)".utf8))
            .map { String(format: "%02x", $0) }.joined()
    }

    static func mergeGuest(guestID: String, userID: String, environment: String,
                           directory: URL = URL.applicationSupportDirectory) throws {
        guard guestID != userID, !guestID.isEmpty, !userID.isEmpty else { return }
        let guest = storageKey(guestID, environment)
        let account = storageKey(userID, environment)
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
            let source = directory.appending(path: "\(prefix)-v1-\(guest).json")
            guard let incoming = try read(source, as: type) else { return }
            let target = directory.appending(path: "\(prefix)-v1-\(account).json")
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

    private func restore() {
        guard !loaded, !retired else { return }
        loaded = true
        if let assignmentsFile, let data = try? Data(contentsOf: assignmentsFile),
           let saved = try? JSONDecoder().decode([String: MealType].self, from: data) {
            assignments = saved
        }
        if let servingsFile, let data = try? Data(contentsOf: servingsFile),
           let saved = try? JSONDecoder().decode([String: [ProductServing]].self, from: data) {
            localServings = saved
        }
        guard let file, let data = try? Data(contentsOf: file),
              let saved = try? JSONDecoder().decode(Store.self, from: data) else { return }
        store = saved
    }

    private func saveAssignments() throws {
        guard let assignmentsFile else { return }
        let directory = assignmentsFile.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(assignments).write(to: assignmentsFile, options: [.atomic, .completeFileProtection])
    }

    // A successful POST to a legacy server can omit all requested serving units.
    // Keep only those missing units outside the rolling diary cache.
    func recordServings(_ product: Product, requested: [ProductServing]?) -> Product {
        guard !retired else { return product }
        restore()
        if let requested {
            let returned = product.servings ?? []
            let missing = returned.isEmpty ? requested : requested.filter { $0.customName != nil && !returned.contains($0) }
            localServings[product.id] = missing.isEmpty ? nil : missing
            try? saveServings()
        }
        return resolvedProduct(product)
    }

    private func saveServings() throws {
        guard let servingsFile else { return }
        let directory = servingsFile.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(localServings).write(to: servingsFile, options: [.atomic, .completeFileProtection])
    }

    private func resolvedProduct(_ product: Product) -> Product {
        guard let fallback = localServings[product.id] else { return product }
        let returned = product.servings ?? []
        let missing = returned.isEmpty ? fallback : fallback.filter { unit in
            unit.customName != nil && !returned.contains { $0.key == unit.key }
        }
        if missing != fallback {
            localServings[product.id] = missing.isEmpty ? nil : missing
            try? saveServings()
        }
        guard !missing.isEmpty else { return product }
        var result = product
        result.servings = returned + missing
        return result
    }

    func resolveServings(_ products: [Product]) -> [Product] {
        restore()
        guard !localServings.isEmpty else { return products }
        return products.map { resolvedProduct($0) }
    }

    func resolve(_ rows: [Entry], supportsMealTypes: Bool) throws -> [Entry] {
        try Task.checkCancellation()
        guard !retired else { throw CancellationError() }
        restore()
        self.supportsMealTypes = supportsMealTypes || rows.contains { $0.mealType != nil }
        guard !assignments.isEmpty || !localServings.isEmpty else { return rows }
        let count = assignments.count
        let result = rows.map { row in
            var item = row
            item.product = resolvedProduct(row.product)
            if row.mealType == nil {
                item.mealType = assignments[row.id]
            } else {
                assignments[row.id] = nil
            }
            return item
        }
        if assignments.count != count { try? saveAssignments() }
        return result
    }

    func moveLocally(_ entry: Entry, to meal: MealType) throws -> Entry {
        guard !retired else { throw CancellationError() }
        var item = entry
        if let rows = cachedEntries(entry.date) {
            guard let latest = rows.first(where: { $0.id == entry.id }) else { throw APIError.invalidResponse }
            item = latest
        }
        let previous = assignments.updateValue(meal, forKey: entry.id)
        do {
            try saveAssignments()
        } catch {
            assignments[entry.id] = previous
            throw error
        }
        item.mealType = meal
        change(item.date, id: item.id, entry: item)
        return item
    }

    func record(_ entry: Entry, assigned: MealType? = nil) -> Entry {
        guard !retired else { return entry }
        restore()
        var item = entry
        item.product = resolvedProduct(entry.product)
        if entry.mealType != nil {
            supportsMealTypes = true
            if assignments.removeValue(forKey: entry.id) != nil { try? saveAssignments() }
        } else {
            if let assigned {
                supportsMealTypes = false
                assignments[entry.id] = assigned
                try? saveAssignments()
            }
            item.mealType = assignments[entry.id]
        }
        change(item.date, id: item.id, entry: item)
        return item
    }

    private func persist() {
        guard !retired, let file else { return }
        for key in store.days.keys.sorted().dropLast(14) { store.days[key] = nil }
        do {
            let data = try JSONEncoder().encode(store)
            try data.write(to: file, options: [.atomic, .completeFileProtection])
        } catch {
            // A failed local write must not turn a successful server write into a retry.
            try? FileManager.default.removeItem(at: file)
        }
    }

    func knownEntry(_ id: String) -> Entry? {
        restore()
        return store.days.values.lazy.flatMap { $0.entries ?? [] }.first { $0.id == id }
    }

    func knownProduct(_ id: String) -> Product? {
        restore()
        return store.days.values.lazy.flatMap { $0.entries ?? [] }.first { $0.product.id == id }?.product
    }

    func cachedEntries(_ day: String) -> [Entry]? {
        restore()
        return store.days[day]?.entries
    }

    func recentEntries(from: String, through: String) -> [Entry] {
        restore()
        return store.days.keys.filter { $0 >= from && $0 <= through }
            .sorted(by: >).flatMap { store.days[$0]?.entries ?? [] }
    }

    func cachedGoals(_ day: String) -> GoalSnapshot? {
        restore()
        guard let daily = store.days[day]?.goals, let current = store.current else { return nil }
        return GoalSnapshot(daily: daily, current: current)
    }

    func entries(_ day: String, fetch: @escaping @Sendable () async throws -> [Entry]) async throws -> [Entry] {
        guard !retired else { throw CancellationError() }
        if let pending = meals[day] { return try await pending.value }
        let task = Task {
            defer { if !Task.isCancelled { meals[day] = nil } }
            let result = try await fetch()
            try Task.checkCancellation()
            if cachedEntries(day) != result {
                store.days[day, default: Day()].entries = result
                persist()
            }
            return result
        }
        meals[day] = task
        return try await task.value
    }

    func goals(_ day: String, fetch: @escaping @Sendable () async throws -> GoalSnapshot) async throws -> GoalSnapshot {
        guard !retired else { throw CancellationError() }
        if let pending = targets[day] { return try await pending.value }
        let task = Task {
            defer { if !Task.isCancelled { targets[day] = nil } }
            let result = try await fetch()
            try Task.checkCancellation()
            restore()
            if store.days[day]?.goals != result.daily || store.current != result.current {
                store.days[day, default: Day()].goals = result.daily
                store.current = result.current
                persist()
            }
            return result
        }
        targets[day] = task
        return try await task.value
    }

    func change(_ day: String, id: String, entry: Entry?) {
        guard !retired else { return }
        meals.removeValue(forKey: day)?.cancel()
        restore()
        if entry == nil, assignments.removeValue(forKey: id) != nil { try? saveAssignments() }
        // Never present a single newly added entry as the full day.
        guard var items = cachedEntries(day) else { return }
        if let index = items.firstIndex(where: { $0.id == id }) {
            if let entry { items[index] = entry } else { items.remove(at: index) }
        } else if let entry {
            items.insert(entry, at: 0)
        }
        store.days[day]?.entries = items
        persist()
    }

    func savedGoals(_ goals: Goals, today: String) {
        guard !retired else { return }
        targets.values.forEach { $0.cancel() }
        targets.removeAll()
        restore()
        store.current = goals
        store.days[today, default: Day()].goals = goals
        persist()
    }

    func signOut() {
        retired = true
        meals.values.forEach { $0.cancel() }
        targets.values.forEach { $0.cancel() }
        meals.removeAll()
        targets.removeAll()
        store = Store()
        assignments.removeAll()
        localServings.removeAll()
        if let file { try? FileManager.default.removeItem(at: file) }
    }
}
