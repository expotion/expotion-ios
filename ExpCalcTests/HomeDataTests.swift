import Foundation
import Testing
@testable import ExpCalc

struct HomeDataTests {
    private func food(_ date: String, _ calories: Double, meal: MealType? = nil) -> Entry {
        Entry(id: UUID().uuidString, grams: 50, date: date,
              product: Product(id: "product", name: "Омлет", caloriesPer100g: calories), mealType: meal)
    }

    @Test func weekIncludesTodayAndDistinguishesZeroFromMissing() throws {
        var home = HomeData.empty(on: try #require(DiaryDay.date("2027-01-03")))
        home.updateMeals([food("2027-01-03", 200), food("2027-01-03", 100, meal: .snack)])
        home.updateHistory(entries: [
            food("2026-12-27", 150), food("2026-12-28", 200), food("2027-01-01", 0), food("2027-01-03", 700)
        ], measurements: [
            Weight(id: "one", kg: 73, date: "2027-01-03", time: "07:00"),
            Weight(id: "two", kg: 72, date: "2027-01-03", time: "09:00")
        ])
        #expect(home.meals.map(\.calories) == [100, 0, 0, 50])
        #expect(home.week == [100, nil, nil, nil, 0, nil, 150])
        #expect(home.weights == [nil, nil, nil, nil, nil, nil, 72.5])
        #expect(home.hasWeight)
        let previous = home
        home.updateHistory(entries: nil, measurements: nil)
        #expect(home == previous)
        home.updateHistory(entries: [], measurements: [])
        #expect(home.week == [nil, nil, nil, nil, nil, nil, 150])
        #expect(!home.hasWeight)
    }

    @Test func rollsHistoryAndResetsDailyContent() throws {
        let home = HomeData.preview
        let date = try #require(Calendar.current.date(byAdding: .day, value: 1, to: home.day))
        let next = home.rolled(to: date)
        #expect(next.sessionID == home.sessionID)
        #expect(next.expert)
        #expect(next.week == Array(home.week.dropFirst()) + [nil])
        #expect(next.weights == Array(home.weights.dropFirst()) + [nil])
        #expect(next.tasks.isEmpty)
        #expect(next.meals.allSatisfy { $0.names.isEmpty })
        #expect(next.water == 0)
        let encoded = try JSONEncoder().encode(next)
        #expect(try JSONDecoder().decode(HomeData.self, from: encoded) == next)
    }

    @Test func waterIsLocalToAccountAndDay() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var home = HomeData.empty(on: .now)
        let date = DiaryDay.key(home.day)
        defaults.set(Data(#"[{"milliliters":250},{"milliliters":100}]"#.utf8), forKey: "expcalc.water.a.entries.\(date)")
        defaults.set(1500, forKey: "expcalc.water.a.goal")
        home.updateWater(userID: "a", defaults: defaults)
        #expect(home.water == 350)
        #expect(home.waterGoal == 1500)
        home.updateWater(userID: "b", defaults: defaults)
        #expect(home.water == 0)
        #expect(home.waterGoal == 2000)
    }
}
