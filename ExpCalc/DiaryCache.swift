import Foundation
import CryptoKit

/// One instance per signed-in tracker. Only confirmed server data is persisted.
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
    private var store = Store()
    private var loaded = false
    private var retired = false
    private var meals: [String: Task<[Entry], Error>] = [:]
    private var targets: [String: Task<GoalSnapshot, Error>] = [:]

    init(userID: String?, environment: String, directory: URL = URL.cachesDirectory) {
        guard let userID, !userID.isEmpty else { file = nil; return }
        let key = SHA256.hash(data: Data("\(environment):\(userID)".utf8))
            .map { String(format: "%02x", $0) }.joined()
        file = directory.appending(path: "diary-v1-\(key).json")
    }

    private func restore() {
        guard !loaded, !retired else { return }
        loaded = true
        guard let file, let data = try? Data(contentsOf: file),
              let saved = try? JSONDecoder().decode(Store.self, from: data) else { return }
        store = saved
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
        if let file { try? FileManager.default.removeItem(at: file) }
    }
}
