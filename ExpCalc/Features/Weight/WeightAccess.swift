protocol WeightReading: Sendable {
    func weights(timed: Bool) async throws -> [Weight]
}

protocol WeightWriting: Sendable {
    func saveWeight(kg: Double, date: String, time: String?) async throws -> Weight
}

protocol WeightDeleting: Sendable {
    func deleteWeight(id: String) async throws
}

extension WeightRepository: WeightReading, WeightWriting, WeightDeleting {}
