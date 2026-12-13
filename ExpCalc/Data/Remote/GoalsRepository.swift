import Foundation

struct GoalsRepository: Sendable {
    let context: RepositoryContext

    func goals(date: String) async throws -> GoalSnapshot {
        try await context.diary.goals(date) { [self] in
            let remote: GoalSnapshot? = try await context.metricRead {
                let result: GoalsEnvelope = try await context.http.send("goals", query: [
                    .init(name: "date", value: date),
                    .init(name: "timeZone", value: TimeZone.autoupdatingCurrent.identifier),
                ])
                return result.snapshot
            }
            if context.session.userID != nil, let saved = try await OfflineMetrics.shared.goals(api: context, date: date, remote: remote) {
                return remote == nil ? saved.cached : saved
            }
            if let remote { return remote }
            if let cached = await context.diary.cachedGoals(date) { return cached }
            return GoalSnapshot(daily: .standard, current: .standard)
        }
    }

    func saveGoals(_ goals: Goals) async throws -> Goals {
        var goals = goals
        goals.hasCustomGoals = true
        let date = DiaryDay.key(.now)
        guard case .goals(let saved, _) = try await OfflineMetrics.shared.submit(.goals(goals, date), api: context)
        else { throw APIError.invalidResponse }
        await context.diary.savedGoals(saved, today: date)
        return saved
    }
}

struct GoalsEnvelope: Decodable {
    let goals: Goals
    let currentGoals: Goals?
    let hasCustomGoals: Bool?

    var snapshot: GoalSnapshot {
        var current = currentGoals ?? goals
        current.hasCustomGoals = hasCustomGoals
        return GoalSnapshot(daily: goals, current: current)
    }
}
