import Foundation

struct MetricRemote: Sendable {
    let http: HTTPClient

    func sendMetric(_ change: MetricChange, timeout: TimeInterval) async throws -> MetricChange {
        switch change {
        case .weight(let item):
            let result: WeightEnvelope = try await http.sendJSON(
                "weights", method: item.time == nil ? "POST" : "PUT",
                body: NewWeight(kg: item.kg, date: item.date, time: item.time)
            )
            guard result.weight.date == item.date, result.weight.time == item.time else { throw APIError.invalidResponse }
            return .weight(result.weight)
        case .removeWeight(let id):
            try await http.delete("weights", id: id)
        case .goals(let goals, let date):
            let update = GoalUpdate(goals: goals, timeZone: TimeZone.autoupdatingCurrent.identifier)
            let result: GoalsEnvelope = try await http.sendJSON("goals", method: "PUT", body: update)
            guard result.goals.hasSameTargets(as: goals) else { throw APIError.goalsNotSaved }
            var saved = result.goals
            saved.hasCustomGoals = true
            return .goals(saved, date)
        case .create(_, let draft):
            let result: RoutineIDEnvelope = try await http.sendJSON("routines", method: "POST", body: draft)
            return .create(result.id, draft)
        case .mark(let id, let date, let completed):
            let completion = RoutineCompletion(id: id, date: date, completed: completed)
            _ = try await http.responseData(
                "routines/completion", method: "PUT", contentType: "application/json",
                body: JSONEncoder().encode(completion), timeout: timeout
            )
        case .rename(let id, let title):
            _ = try await http.responseData(
                "routines", method: "PATCH", contentType: "application/json",
                body: JSONEncoder().encode(RoutineRename(id: id, title: title))
            )
        case .archive(let id, let date):
            _ = try await http.responseData("routines", method: "DELETE", query: [
                .init(name: "id", value: id), .init(name: "date", value: date),
            ])
        }
        return change
    }
}

private struct RoutineIDEnvelope: Decodable { let id: String }
private struct NewWeight: Encodable { let kg: Double; let date: String; let time: String? }
private struct WeightEnvelope: Decodable { let weight: Weight }
struct GoalUpdate: Encodable {
    let goals: Goals
    let timeZone: String

    private enum CodingKeys: String, CodingKey {
        case cal, prot, fat, carb, mode, targetWeightKg, weeklyChangeKg, timeZone
    }

    func encode(to encoder: Encoder) throws {
        var body = encoder.container(keyedBy: CodingKeys.self)
        try body.encode(goals.cal, forKey: .cal)
        try body.encode(goals.prot, forKey: .prot)
        try body.encode(goals.fat, forKey: .fat)
        try body.encode(goals.carb, forKey: .carb)
        try body.encodeIfPresent(goals.mode, forKey: .mode)
        // Explicit null clears a previously saved weight plan.
        try body.encode(goals.targetWeightKg, forKey: .targetWeightKg)
        try body.encode(goals.weeklyChangeKg, forKey: .weeklyChangeKg)
        try body.encode(timeZone, forKey: .timeZone)
    }
}
