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

    @Test func weightPeriodsKeepGapsAndRollAcrossYears() throws {
        var home = HomeData.empty(on: try #require(DiaryDay.date("2026-12-31")))
        home.updateHistory(entries: nil, measurements: [
            Weight(id: "old", kg: 90, date: "2026-06-30"),
            Weight(id: "first", kg: 80, date: "2026-07-01"),
            Weight(id: "boundary", kg: 76, date: "2026-12-02"),
            Weight(id: "daily", kg: 74, date: "2026-12-31"),
            Weight(id: "a", kg: 71, date: "2026-12-31", time: "07:01"),
            Weight(id: "b", kg: 73, date: "2026-12-31", time: "07:50"),
            Weight(id: "future", kg: 55, date: "2027-01-01")
        ])
        #expect(home.weightSeries(.day).count == 24)
        #expect(home.weightSeries(.day)[7] == 72)
        #expect(home.weightSeries(.day).compactMap { $0 } == [72])
        #expect(home.weightSeries(.month).count == 30)
        #expect(home.weightSeries(.month)[0] == 76)
        #expect(home.weightSeries(.week) == Array(home.weightSeries(.month).suffix(7)))
        #expect(home.weightSeries(.sixMonths) == [80, nil, nil, nil, nil, 73.5])
        let next = home.rolled(to: try #require(DiaryDay.date("2027-01-01")))
        #expect(next.weightSeries(.day).allSatisfy { $0 == nil })
        #expect(next.weightSeries(.month).compactMap { $0 }.count == 1)
        #expect(next.weightSeries(.sixMonths) == [nil, nil, nil, nil, 73.5, nil])
        let encoded = try JSONEncoder().encode(home)
        #expect(try JSONDecoder().decode(HomeData.self, from: encoded) == home)
    }

    @Test func legacySnapshotStillProvidesWeekWithoutInventedTimes() throws {
        let data = try JSONEncoder().encode(HomeData.preview)
        let home = try JSONDecoder().decode(HomeData.self, from: data)
        #expect(home.weightSeries(.day).allSatisfy { $0 == nil })
        #expect(Array(home.weightSeries(.month).suffix(7)) == home.weights)
        #expect(home.weightSeries(.sixMonths).count == 6)
    }

    @Test func widgetPermissionsSurviveMidnightAndExpireAtTheExactInstant() throws {
        var home = HomeData.preview
        let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: home.day))
        let expiry = tomorrow.addingTimeInterval(3_600)
        home.expert = false
        home.features = WidgetFeatures(fullAccess: true, weight: false, routine: true, voice: true,
                                       barcode: false, more: true, expiresAt: expiry)
        let encoded = try JSONEncoder().encode(home)
        let next = try JSONDecoder().decode(HomeData.self, from: encoded).rolled(to: tomorrow)
        #expect(next.features == home.features)
        #expect(next.allowsRoutine)
        #expect(!next.allowsWeight)
        #expect(next.rolled(to: expiry.addingTimeInterval(-1)).features?.voice == true)
        let limited = next.rolled(to: expiry)
        #expect(!limited.allowsRoutine)
        #expect(!limited.allowsWeight)
        #expect(limited.features?.voice == false)
        #expect(limited.features?.more == false)
        #expect(limited.features?.fullAccess == false)
    }

    @Test func staleWidgetCannotToggleDisabledRoutine() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let inbox = RoutineInbox(directory: dir)
        var home = HomeData.preview
        #expect(home.allowsRoutine)
        #expect(home.allowsWeight)
        home.features = WidgetFeatures(fullAccess: true, weight: true, routine: false, voice: false,
                                       barcode: true, more: true, expiresAt: nil)
        #expect(throws: CancellationError.self) {
            try inbox.toggle(day: home.day, session: home.sessionID.uuidString, id: "workout", load: { home })
        }
        #expect(inbox.overlay(home) == home)
        var snapshot = NutritionSnapshot.preview
        snapshot.showsRoutineInActivity = true
        snapshot.features = home.features
        #expect(snapshot.routineTitles == nil)
    }

    @Test func routineInboxCoalescesTapsAndPreservesInFlightWorker() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let inbox = RoutineInbox(directory: dir)
        var home = HomeData.preview
        let session = home.sessionID.uuidString
        func tap(_ id: String) throws {
            try inbox.toggle(day: home.day, session: session, id: id, load: { home })
        }
        try tap("workout")
        #expect(RoutineInbox(directory: dir).overlay(home).tasks[1].completed)
        try tap("workout")
        #expect(!inbox.overlay(home).tasks[1].completed)
        try tap("workout")
        try inbox.drain(load: { home }) { home = $0 }
        let token = try #require(home.pendingMarks?.first?.token)
        #expect(home.tasks[1].completed)
        try tap("workout")
        try tap("walk")
        try inbox.drain(load: { home }) { home = $0 }
        #expect(home.pendingMarks?.first?.token == token)
        #expect(home.pendingMarks?.first?.desired == false)
        #expect(home.pendingMarks?.count == 2)
        #expect(home.tasks.allSatisfy { !$0.completed })
        try inbox.drain(load: { home }) { _ in Issue.record("duplicate drain") }
        try tap("walk")
        let next = home.rolled(to: try #require(Calendar.current.date(byAdding: .day, value: 1, to: home.day)))
        #expect(inbox.overlay(next).tasks.isEmpty)
        #expect(next.pendingMarks == home.pendingMarks)
    }

    @Test func routineInboxRejectsStaleSessionAndDay() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let inbox = RoutineInbox(directory: dir)
        let home = HomeData.preview
        try inbox.toggle(day: home.day, session: home.sessionID.uuidString, id: "walk", load: { home })
        let other = HomeData.preview
        #expect(inbox.overlay(other) == other)
        try inbox.drain(load: { other }) { _ in Issue.record("cross-account write") }
        #expect(throws: CancellationError.self) {
            try inbox.toggle(day: home.day, session: home.sessionID.uuidString, id: "walk", load: { other })
        }
        #expect(throws: CancellationError.self) {
            try inbox.toggle(day: .distantPast, session: home.sessionID.uuidString, id: "walk", load: { home })
        }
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
        home.features = WidgetFeatures(fullAccess: true, weight: true, routine: false, voice: true,
                                       barcode: true, more: true, expiresAt: nil)
        #expect(home.allowsWater)
        home.features?.water = false
        home.updateWater(userID: "a", defaults: defaults)
        #expect(!home.allowsWater)
        #expect(home.water == 0 && home.waterGoal == 0)
        home.features?.water = true
        home.updateWater(userID: "a", defaults: defaults)
        #expect(home.water == 350 && home.waterGoal == 1500)
        home.updateWater(userID: "b", defaults: defaults)
        #expect(home.water == 0)
        #expect(home.waterGoal == 2000)
    }
}
