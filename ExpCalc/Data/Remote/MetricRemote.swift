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
            let update = GoalUpdate(
                cal: goals.cal, prot: goals.prot, fat: goals.fat, carb: goals.carb,
                mode: goals.mode, timeZone: TimeZone.autoupdatingCurrent.identifier
            )
            let result: GoalsEnvelope = try await http.sendJSON("goals", method: "PUT", body: update)
            guard result.goals.hasSameTargets(as: goals) else { throw APIError.goalsNotSaved }
            return .goals(result.goals, date)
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
private struct GoalUpdate: Encodable {
    let cal: Double
    let prot: Double
    let fat: Double
    let carb: Double
    let mode: NutritionGoalMode?
    let timeZone: String
}
