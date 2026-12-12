import Foundation

struct WeightRepository: Sendable {
    let context: RepositoryContext

    func weights(timed: Bool = false) async throws -> [Weight] {
        let result: WeightsEnvelope? = try await context.metricRead {
            try await context.http.send("weights", query: timed ? [.init(name: "timed", value: "1")] : [])
        }
        guard context.session.userID != nil else { return result?.weights ?? [] }
        return try await OfflineMetrics.shared.weights(api: context.storageClient, timed: timed, remote: result?.weights)
    }

    func saveWeight(kg: Double, date: String, time: String? = nil) async throws -> Weight {
        guard kg.isFinite, kg > 0 else { throw APIError.invalidRequest }
        let item = Weight(id: "offline-" + UUID().uuidString, kg: kg, date: date, time: time)
        guard case .weight(let saved) = try await OfflineMetrics.shared.submit(.weight(item), api: context.storageClient)
        else { throw APIError.invalidResponse }
        return saved
    }

    func deleteWeight(id: String) async throws {
        _ = try await OfflineMetrics.shared.submit(.removeWeight(id), api: context.storageClient)
    }
}

private struct WeightsEnvelope: Decodable { let weights: [Weight] }
