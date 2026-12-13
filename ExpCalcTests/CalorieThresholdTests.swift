import Testing
@testable import ExpCalc

struct CalorieThresholdTests {
    private func day(_ calories: Double, key: String = "today", goal: Double = 2000) -> DiaryDaySummary {
        let product = Product(id: "test", name: "Тест", caloriesPer100g: 100)
        let entry = Entry(id: "1", grams: calories, date: key, product: product)
        var goals = Goals.standard
        goals.cal = goal
        return DiaryDaySummary(key: key, entries: [entry], goals: goals)
    }

    @Test func onlyUpwardCrossingOnSameDay() {
        #expect(!day(12000).crossedCalorieThreshold(from: day(0)))
        #expect(day(12001).crossedCalorieThreshold(from: day(12000)))
        #expect(!day(15000).crossedCalorieThreshold(from: day(12001)))
        #expect(!day(1000).crossedCalorieThreshold(from: day(12001)))
        #expect(!day(12001).crossedCalorieThreshold(from: day(1000, key: "yesterday")))
        #expect(!day(12001).crossedCalorieThreshold(from: day(12001, goal: 3000)))
        #expect(!day(12001, goal: 0).crossedCalorieThreshold(from: day(0, goal: 0)))
    }
}
