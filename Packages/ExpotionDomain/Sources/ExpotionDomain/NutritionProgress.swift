public enum NutritionGoalMode: String, Codable, CaseIterable, Hashable, Sendable {
    case lose, maintain, gain
}

public struct NutritionProgress: Sendable {
    public let ratio: Double
    public let mode: NutritionGoalMode

    public init(value: Double, goal: Double, mode: NutritionGoalMode) {
        self.mode = mode
        guard value.isFinite, goal.isFinite, value > 0, goal > 0 else {
            ratio = 0
            return
        }
        ratio = min(value / goal, Double.greatestFiniteMagnitude)
    }

    public var base: Double { min(ratio, 1) }
    public var overflow: Double { min(max(ratio - 1, 0), 1) }
}
