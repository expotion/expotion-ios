import Foundation
import Testing
@testable import ExpCalc

struct NutritionProgressTests {
    @MainActor @Test func oneRareMealAnimationPerHundredPossibleRolls() {
        let outcomes = (0..<100).filter { MealArtwork.Tap.roll($0).rare }
        #expect(outcomes == [0])
        #expect(MealArtwork.Tap.roll(1) != MealArtwork.Tap.roll(1))
    }

    @Test(arguments: [
        (calories: 1_500.0, ratio: 0.75, base: 0.75, overflow: 0.0),
        (calories: 2_000.0, ratio: 1.0, base: 1.0, overflow: 0.0),
        (calories: 2_200.0, ratio: 1.1, base: 1.0, overflow: 0.1),
        (calories: 3_994.0, ratio: 1.997, base: 1.0, overflow: 0.997),
        (calories: 4_000.0, ratio: 2.0, base: 1.0, overflow: 1.0),
        (calories: 5_000.0, ratio: 2.5, base: 1.0, overflow: 1.0)
    ])
    func keepsTheActualRatioAndCapsTheTwoArcs(example: (calories: Double, ratio: Double, base: Double, overflow: Double)) {
        for mode in NutritionGoalMode.allCases {
            let progress = NutritionProgress(value: example.calories, goal: 2_000, mode: mode)
            #expect(abs(progress.ratio - example.ratio) < 1e-9)
            #expect(abs(progress.base - example.base) < 1e-9)
            #expect(abs(progress.overflow - example.overflow) < 1e-9)
            #expect(progress.mode == mode)
        }
    }

    @Test
    func invalidTotalsAndGoalsDoNotProduceProgress() {
        #expect(NutritionProgress(value: 100, goal: 0, mode: .maintain).ratio == 0)
        #expect(NutritionProgress(value: 100, goal: -1, mode: .maintain).ratio == 0)
        #expect(NutritionProgress(value: 100, goal: .infinity, mode: .maintain).ratio == 0)
        #expect(NutritionProgress(value: .nan, goal: 2_000, mode: .maintain).ratio == 0)
        #expect(NutritionProgress(value: -100, goal: 2_000, mode: .maintain).ratio == 0)
    }

    @Test
    func olderGoalsAndWidgetPayloadsUseMaintenance() throws {
        let goals = try JSONDecoder().decode(Goals.self, from: Data("""
            {"cal":2000,"prot":150,"fat":67,"carb":250}
            """.utf8))
        let oldSnapshot = try JSONDecoder().decode(NutritionSnapshot.self, from: Data("""
            {"day":0,"calories":2200,"calorieGoal":2000,"protein":165,"proteinGoal":150,
             "fat":30,"fatGoal":67,"carbs":280,"carbGoal":250}
            """.utf8))
        #expect(goals.goalMode == .maintain)
        #expect(oldSnapshot.goalMode == .maintain)
        #expect(oldSnapshot.calorieProgress.overflow > 0)
    }
}
