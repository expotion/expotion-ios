import Foundation

public struct Goals: Codable, Hashable, Sendable {
    public var cal: Double
    public var prot: Double
    public var fat: Double
    public var carb: Double
    public var mode: NutritionGoalMode? = nil
    public var targetWeightKg: Double?
    /// Signed change in kilograms per week. Negative values mean weight loss.
    public var weeklyChangeKg: Double?
    /// Unknown for legacy responses and local fallback goals.
    public var hasCustomGoals: Bool?

    public static let standard = Goals(cal: 2_000, prot: 150, fat: 67, carb: 250)
    public var goalMode: NutritionGoalMode { mode ?? .maintain }

    public func hasSameTargets(as other: Goals) -> Bool {
        cal == other.cal && prot == other.prot && fat == other.fat && carb == other.carb
            && goalMode == other.goalMode
            && targetWeightKg == other.targetWeightKg && weeklyChangeKg == other.weeklyChangeKg
    }

    public init(
        cal: Double,
        prot: Double,
        fat: Double,
        carb: Double,
        mode: NutritionGoalMode? = nil,
        targetWeightKg: Double? = nil,
        weeklyChangeKg: Double? = nil,
        hasCustomGoals: Bool? = nil
    ) {
        self.cal = cal
        self.prot = prot
        self.fat = fat
        self.carb = carb
        self.mode = mode
        self.targetWeightKg = targetWeightKg
        self.weeklyChangeKg = weeklyChangeKg
        self.hasCustomGoals = hasCustomGoals
    }
}
