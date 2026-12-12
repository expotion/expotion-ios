import Foundation
import CryptoKit

enum MetricChange: Codable, Sendable {
    case weight(Weight)
    case removeWeight(String)
    case goals(Goals, String)
    case create(String, RoutineDraft)
    case rename(String, String)
    case mark(String, String, Bool)
    case archive(String, String)

    func resolved(_ ids: [String: String]) -> MetricChange {
        switch self {
        case .removeWeight(let id): .removeWeight(ids[id] ?? id)
        case .rename(let id, let title): .rename(ids[id] ?? id, title)
        case .mark(let id, let date, let done): .mark(ids[id] ?? id, date, done)
        case .archive(let id, let date): .archive(ids[id] ?? id, date)
        default: self
        }
    }
}

actor OfflineMetrics {
    static let shared = OfflineMetrics()
    private let directory: URL
    private var states: [URL: State] = [:]
    private var flushing = Set<URL>()

    init(directory: URL = .applicationSupportDirectory) { self.directory = directory }

    private struct Pending: Codable {
        let change: MetricChange
        // A POST without an acknowledgement must be reconciled before another attempt.
        var existingIDs: Set<String>?
    }

    private struct State: Codable {
        var weights: [Weight] = []
        var days: [String: RoutineDay] = [:]
        var current: Goals?
        var daily: [String: Goals] = [:]
        var pending: [Pending] = []
        var ids: [String: String] = [:]

        mutating func apply(_ change: MetricChange) {
            switch change.resolved(ids) {
            case .weight(let value):
                weights.removeAll { $0.date == value.date && $0.time == value.time }
                weights.append(value)
            case .removeWeight(let id):
                weights.removeAll { $0.id == id }
            case .goals(let value, let date):
                current = value
                daily[date] = value
            case .create(let id, let draft):
                if days[draft.date] == nil { days[draft.date] = RoutineDay(date: draft.date, items: []) }
                for day in days.keys where day >= draft.date {
                    guard draft.recurrence == .daily || day == draft.date else { continue }
                    if draft.recurrence == .daily, let weekdays = draft.weekdays, let date = DiaryDay.date(day) {
                        let weekday = Calendar(identifier: .gregorian).component(.weekday, from: date)
                        guard weekdays.contains((weekday + 5) % 7 + 1) else { continue }
                    }
                    guard days[day]?.items.contains(where: { $0.id == id }) == false else { continue }
                    days[day]?.items.append(RoutineItem(id: id, title: draft.title, completed: false))
                }
            case .archive(let id, let date):
                for day in days.keys where day >= date { days[day]?.items.removeAll { $0.id == id } }
            case .rename(let id, let title):
                for day in days.keys {
                    if let i = days[day]?.items.firstIndex(where: { $0.id == id }) { days[day]?.items[i].title = title }
                }
            case .mark(let id, let date, let completed):
                if let i = days[date]?.items.firstIndex(where: { $0.id == id }) {
                    days[date]?.items[i].completed = completed
                }
            }
        }

        mutating func overlay() {
            for item in pending { apply(item.change) }
        }

        mutating func confirm(_ input: MetricChange, _ result: MetricChange) {
            switch (input, result) {
            case (.weight(let local), .weight(let saved)) where local.id.hasPrefix("offline-"):
                ids[local.id] = saved.id
            case (.create(let local, _), .create(let saved, _)):
                ids[local] = saved
                for day in days.keys {
                    guard var row = days[day], let item = row.items.first(where: { $0.id == local }) else { continue }
                    row.items.removeAll { $0.id == local || $0.id == saved }
                    row.items.append(RoutineItem(id: saved, title: item.title, completed: item.completed))
                    days[day] = row
                }
            default: break
            }
            apply(result)
            overlay()
        }
    }

    private func key(_ api: APIClient) throws -> URL {
        guard let id = api.userID, !id.isEmpty else { throw APIError.invalidRequest }
        let hash = SHA256.hash(data: Data("\(api.cacheEnvironment):\(id)".utf8))
            .map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: "offline-metrics-v1-\(hash).json")
    }

    private func load(_ file: URL) throws -> State {
        if let state = states[file] { return state }
        do {
            let state = try JSONDecoder().decode(State.self, from: Data(contentsOf: file))
            states[file] = state
            return state
        } catch CocoaError.fileReadNoSuchFile {
            return State()
        }
    }

    private func persist(_ state: State, _ file: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        states[file] = state
    }

    func pendingCount(api: APIClient) -> Int {
        guard let file = try? key(api) else { return 0 }
        return (try? load(file).pending.count) ?? 1
    }

    func weights(api: APIClient, timed: Bool, remote: [Weight]?) throws -> [Weight] {
        let file = try key(api)
        var state = try load(file)
        if let remote {
            let previous = state.weights
            state.weights = remote + (timed ? [] : previous.filter { $0.time != nil })
            state.overlay()
            if state.weights != previous { try? persist(state, file) }
        }
        return state.weights.filter { timed || $0.time == nil }.sorted { ($0.date, $0.time ?? "") < ($1.date, $1.time ?? "") }
    }

    func goals(api: APIClient, date: String, remote: GoalSnapshot?) throws -> GoalSnapshot? {
        let file = try key(api)
        var state = try load(file)
        if let remote, state.current != remote.current || state.daily[date] != remote.daily {
            state.current = remote.current
            state.daily[date] = remote.daily
            state.overlay()
            try? persist(state, file)
        }
        guard let current = state.current else { return nil }
        return GoalSnapshot(daily: state.daily[date] ?? current, current: current)
    }

    func days(api: APIClient, from: String, to: String, remote: [RoutineDay]?) throws -> [RoutineDay] {
        let file = try key(api)
        var state = try load(file)
        let changed = remote?.contains { state.days[$0.date] != $0 } == true
        if let remote {
            for day in remote { state.days[day.date] = day }
        } else if var day = DiaryDay.date(from) {
            let calendar = Calendar(identifier: .gregorian)
            while DiaryDay.key(day) <= to {
                let key = DiaryDay.key(day)
                if state.days[key] == nil { state.days[key] = RoutineDay(date: key, items: []) }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        state.overlay()
        if changed { try? persist(state, file) }
        return state.days.values.filter { from <= $0.date && $0.date <= to }.sorted { $0.date < $1.date }
    }

    func submit(_ change: MetricChange, api: APIClient, timeout: TimeInterval = 60) async throws -> MetricChange {
        guard api.userID != nil else { return try await api.sendMetric(change, timeout: timeout) }
        let file = try key(api)
        let offline = await OfflineStore.shared.isOffline(api: api)
        var state = try load(file)
        let pending = Pending(change: change)
        let backlog = !state.pending.isEmpty
        if !offline && !backlog {
            let resolved = change.resolved(state.ids)
            do {
                let result = try await api.sendMetric(resolved, timeout: timeout)
                state = try load(file)
                state.confirm(resolved, result)
                try? persist(state, file)
                return result
            } catch {
                guard api.managedConnection, !Task.isCancelled, ConnectionRegion.needsCheck(error) else { throw error }
                // Never replay an unacknowledged live routine POST without a pre-send baseline.
                if case APIError.failed = error { throw error }
                if case .create = change, let failure = error as? URLError,
                   [.timedOut, .networkConnectionLost].contains(failure.code) { throw error }
                state = try load(file)
            }
        }
        state.pending.append(pending)
        state.apply(change)
        try persist(state, file)
        if !offline && backlog { Task { await self.sync(api: api) } }
        return change
    }

    func sync(api: APIClient) async {
        guard let file = try? key(api), flushing.insert(file).inserted else { return }
        defer { flushing.remove(file) }
        do {
            while !Task.isCancelled, let first = try load(file).pending.first {
                var state = try load(file)
                let change = first.change.resolved(state.ids)
                var reconciled: MetricChange?
                if case .create(_, let draft) = change {
                    // A repeating task may first occur several days after its start date.
                    let start = DiaryDay.date(draft.date)
                    let end = start.flatMap { Calendar(identifier: .gregorian).date(byAdding: .day, value: 6, to: $0) }
                    let to = draft.recurrence == .daily ? end.map(DiaryDay.key) ?? draft.date : draft.date
                    let days = try await api.remoteRoutineDays(from: draft.date, to: to)
                    let matches = Set(days.flatMap(\.items).filter { $0.title == draft.title }.map(\.id))
                    if let existing = first.existingIDs {
                        let fresh = matches.subtracting(existing)
                        guard fresh.count <= 1 else { return }
                        if let id = fresh.first { reconciled = .create(id, draft) }
                    } else {
                        state = try load(file)
                        state.pending[0].existingIDs = matches
                        try persist(state, file)
                    }
                }
                let saved: MetricChange
                if let reconciled { saved = reconciled }
                else {
                    do { saved = try await api.sendMetric(change, timeout: 15) }
                    catch APIError.failed(status: 404, message: _) {
                        switch change {
                        case .removeWeight, .archive: saved = change
                        default: return
                        }
                    }
                }
                state = try load(file)
                state.pending.removeFirst()
                state.confirm(change, saved)
                try persist(state, file)
            }
        } catch {
            // Keep the durable queue intact until the next successful reconnect.
        }
    }
}
