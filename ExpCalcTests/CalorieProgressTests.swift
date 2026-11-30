import Testing
@testable import ExpCalc

struct CalorieProgressTests {
    @Test(arguments: [
        (calories: 1_500.0, ratio: 0.75, base: 0.75, overflow: 0.0),
        (calories: 2_000.0, ratio: 1.0, base: 1.0, overflow: 0.0),
        (calories: 2_200.0, ratio: 1.1, base: 1.0, overflow: 0.1),
        (calories: 3_994.0, ratio: 1.997, base: 1.0, overflow: 0.997),
        (calories: 4_000.0, ratio: 2.0, base: 1.0, overflow: 1.0),
        (calories: 5_000.0, ratio: 2.5, base: 1.0, overflow: 1.0)
    ])
    func keepsTheActualRatioAndCapsTheTwoArcs(example: (calories: Double, ratio: Double, base: Double, overflow: Double)) {
        let progress = CalorieProgress(calories: example.calories, goal: 2_000)
        #expect(abs(progress.ratio - example.ratio) < 1e-9)
        #expect(abs(progress.base - example.base) < 1e-9)
        #expect(abs(progress.overflow - example.overflow) < 1e-9)
    }

    @Test
    func invalidTotalsAndGoalsDoNotProduceProgress() {
        #expect(CalorieProgress(calories: 100, goal: 0).ratio == 0)
        #expect(CalorieProgress(calories: 100, goal: -1).ratio == 0)
        #expect(CalorieProgress(calories: 100, goal: .infinity).ratio == 0)
        #expect(CalorieProgress(calories: .nan, goal: 2_000).ratio == 0)
        #expect(CalorieProgress(calories: -100, goal: 2_000).ratio == 0)
    }
}
