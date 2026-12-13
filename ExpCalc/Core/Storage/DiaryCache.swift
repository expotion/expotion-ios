import Foundation

/// One instance per signed-in tracker.
/// The diary and widgets share in-flight reads, never a persistent network response.
actor DiaryCache {
    private static let retainedDays = 14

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
    private var servings: ServingOverrides
    private var store = Store()
    private var loaded = false
    private var retired = false
    private var meals: [String: Task<[Entry], Error>] = [:]
    private var targets: [String: Task<GoalSnapshot, Error>] = [:]

    init(userID: String?, environment: String, directory: URL = URL.cachesDirectory) {
        guard let userID, !userID.isEmpty else {
            file = nil
            assignmentsFile = nil
            servings = ServingOverrides(file: nil)
            return
        }
        let account = AccountStorage(userID: userID, environment: environment)
        assignmentsFile = account.file("meal-types", in: URL.applicationSupportDirectory)
        servings = ServingOverrides(file: account.file("product-servings", in: .applicationSupportDirectory))
        file = account.file("diary", in: directory)
    }

    private func restore() {
        guard !loaded, !retired else { return }
        loaded = true
        if let assignmentsFile, let data = try? Data(contentsOf: assignmentsFile),
           let saved = try? JSONDecoder().decode([String: MealType].self, from: data) {
            assignments = saved
        }
        servings.restore()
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
        return servings.record(product, requested: requested)
    }

    func resolveServings(_ products: [Product]) -> [Product] {
        restore()
        return servings.resolve(products)
    }

    func resolve(_ rows: [Entry], supportsMealTypes: Bool) throws -> [Entry] {
        try Task.checkCancellation()
        guard !retired else { throw CancellationError() }
        restore()
        self.supportsMealTypes = supportsMealTypes || rows.contains { $0.mealType != nil }
        guard !assignments.isEmpty || !servings.isEmpty else { return rows }
        let count = assignments.count
        let result = rows.map { row in
            var item = row
            item.product = servings.resolve(row.product)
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
        item.product = servings.resolve(entry.product)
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
        for key in store.days.keys.sorted().dropLast(Self.retainedDays) { store.days[key] = nil }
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
        return GoalSnapshot(daily: daily, current: current).cached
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

    func replaceProduct(_ product: Product) {
        guard !retired else { return }
        restore()
        // In-flight reads may still return the pre-edit nutrition.
        for task in meals.values { task.cancel() }
        meals.removeAll()
        var changed = false
        for day in Array(store.days.keys) {
            guard var rows = store.days[day]?.entries else { continue }
            let matches = rows.indices.filter { rows[$0].product.id == product.id }
            guard !matches.isEmpty else { continue }
            for index in matches { rows[index].product = product }
            store.days[day]?.entries = rows
            changed = true
        }
        if changed { persist() }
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
        servings.clearMemory()
        if let file { try? FileManager.default.removeItem(at: file) }
    }
}
