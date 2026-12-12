import Foundation

public struct Goals: Codable, Hashable, Sendable {
    public var cal: Double
    public var prot: Double
    public var fat: Double
    public var carb: Double
    public var mode: NutritionGoalMode? = nil

    public static let standard = Goals(cal: 2_000, prot: 150, fat: 67, carb: 250)
    public var goalMode: NutritionGoalMode { mode ?? .maintain }

    public func hasSameTargets(as other: Goals) -> Bool {
        cal == other.cal && prot == other.prot && fat == other.fat && carb == other.carb
            && goalMode == other.goalMode
    }

    public init(
        cal: Double,
        prot: Double,
        fat: Double,
        carb: Double,
        mode: NutritionGoalMode? = nil
    ) {
        self.cal = cal
        self.prot = prot
        self.fat = fat
        self.carb = carb
        self.mode = mode
    }
}
