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

    @Test func exactThresholdAndLeapBothTrigger() {
        #expect(!day(6439.99).crossedCalorieThreshold(from: day(0)))
        #expect(day(6440).crossedCalorieThreshold(from: day(6439.99)))
        #expect(day(6441).crossedCalorieThreshold(from: day(6439)))
        #expect(day(4830, goal: 1500).crossedCalorieThreshold(from: day(4829, goal: 1500)))
    }

    @Test func stayingAtOrAboveThresholdDoesNotRetrigger() {
        #expect(!day(6440).crossedCalorieThreshold(from: day(6440)))
        #expect(!day(6441).crossedCalorieThreshold(from: day(6440)))
        #expect(!day(15000).crossedCalorieThreshold(from: day(6441)))
        #expect(!day(1000).crossedCalorieThreshold(from: day(6441)))
    }

    @Test func requiresSameDayAndUnchangedValidGoal() {
        #expect(!day(6440).crossedCalorieThreshold(from: day(1000, key: "yesterday")))
        #expect(!day(6440).crossedCalorieThreshold(from: day(6440, goal: 3000)))
        #expect(!day(6440, goal: 0).crossedCalorieThreshold(from: day(0, goal: 0)))
    }
}
