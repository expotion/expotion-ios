import Foundation

actor OfflineMetrics {
    static let shared = OfflineMetrics()
    private var snapshots: AccountSnapshotStore<MetricSnapshot>
    private var flushing = Set<URL>()

    func retire(_ api: any StorageIdentity) throws {
        try snapshots.retire(api)
    }

    init(directory: URL = .applicationSupportDirectory) {
        snapshots = AccountSnapshotStore(directory: directory, prefix: "offline-metrics",
                                         protection: .completeFileProtectionUntilFirstUserAuthentication)
    }

    private func load(_ file: URL) throws -> MetricSnapshot {
        try snapshots.read(file, default: MetricSnapshot())
    }

    func pendingCount(api: any StorageIdentity) -> Int {
        guard let file = try? snapshots.file(api) else { return 0 }
        return (try? load(file).pending.count) ?? 1
    }

    func weights(api: any StorageIdentity, timed: Bool, remote: [Weight]?) throws -> [Weight] {
        let file = try snapshots.file(api)
        var state = try load(file)
        if let remote {
            let previous = state.weights
            state.weights = remote + (timed ? [] : previous.filter { $0.time != nil })
            state.overlay()
            if state.weights != previous { try? snapshots.save(state, to: file) }
        }
        return state.weights.filter { timed || $0.time == nil }.sorted { ($0.date, $0.time ?? "") < ($1.date, $1.time ?? "") }
    }

    func goals(api: any StorageIdentity, date: String, remote: GoalSnapshot?) throws -> GoalSnapshot? {
        let file = try snapshots.file(api)
        var state = try load(file)
        if let remote, state.current != remote.current || state.daily[date] != remote.daily {
            state.current = remote.current
            state.daily[date] = remote.daily
            state.overlay()
            try? snapshots.save(state, to: file)
        }
        guard let current = state.current else { return nil }
        return GoalSnapshot(daily: state.daily[date] ?? current, current: current)
    }

    func days(api: any StorageIdentity, from: String, to: String, remote: [RoutineDay]?) throws -> [RoutineDay] {
        let file = try snapshots.file(api)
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
        if changed { try? snapshots.save(state, to: file) }
        return state.days.values.filter { from <= $0.date && $0.date <= to }.sorted { $0.date < $1.date }
    }

    func submit(_ change: MetricChange, api: some MetricSyncScope, timeout: TimeInterval = OfflineSyncPolicy.submissionTimeout) async throws -> MetricChange {
        guard api.userID != nil else { return try await api.metricRemote.sendMetric(change, timeout: timeout) }
        let file = try snapshots.file(api)
        let offline = await OfflineStore.shared.isOffline(api: api)
        var state = try load(file)
        let pending = PendingMetric(change: change)
        let backlog = !state.pending.isEmpty
        if !offline && !backlog {
            let resolved = change.resolved(state.ids)
            do {
                let result = try await api.metricRemote.sendMetric(resolved, timeout: timeout)
                state = try load(file)
                state.confirm(resolved, result)
                try? snapshots.save(state, to: file)
                return result
            } catch {
                guard api.managedConnection, !Task.isCancelled, HTTPPolicy.needsCheck(error) else { throw error }
                // Never replay an unacknowledged live routine POST without a pre-send baseline.
                if case APIError.failed = error { throw error }
                if case .create = change, let failure = error as? URLError,
                   [.timedOut, .networkConnectionLost].contains(failure.code) { throw error }
                state = try load(file)
            }
        }
        state.pending.append(pending)
        state.apply(change)
        try snapshots.save(state, to: file)
        if !offline && backlog { Task { await self.sync(api: api) } }
        return change
    }

    func sync(api: some MetricSyncScope) async {
        guard let file = try? snapshots.file(api), flushing.insert(file).inserted else { return }
        defer { flushing.remove(file) }
        do {
            while !Task.isCancelled, let first = try load(file).pending.first {
                var state = try load(file)
                let change = first.change.resolved(state.ids)
                var reconciled: MetricChange?
                if case .create(_, let draft) = change {
                    // A repeating task may first occur several days after its start date.
                    let start = DiaryDay.date(draft.date)
                    let end = start.flatMap { Calendar(identifier: .gregorian).date(byAdding: .day, value: OfflineSyncPolicy.routineLookaheadDays, to: $0) }
                    let to = draft.recurrence == .daily ? end.map(DiaryDay.key) ?? draft.date : draft.date
                    let days = try await api.routineRepository.remoteRoutineDays(from: draft.date, to: to)
                    let matches = Set(days.flatMap(\.items).filter { $0.title == draft.title }.map(\.id))
                    if let existing = first.existingIDs {
                        let fresh = matches.subtracting(existing)
                        guard fresh.count <= 1 else { return }
                        if let id = fresh.first { reconciled = .create(id, draft) }
                    } else {
                        state = try load(file)
                        state.pending[0].existingIDs = matches
                        try snapshots.save(state, to: file)
                    }
                }
                let saved: MetricChange
                if let reconciled { saved = reconciled }
                else {
                    do { saved = try await api.metricRemote.sendMetric(change, timeout: OfflineSyncPolicy.replayTimeout) }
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
                try snapshots.save(state, to: file)
            }
        } catch {
            // Keep the durable queue intact until the next successful reconnect.
        }
    }
}
