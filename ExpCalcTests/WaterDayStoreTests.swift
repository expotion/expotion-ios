import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct WaterDayStoreTests {
    @Test func delayedRemovalReadsLatestValueAndKeepsAccountAndDay() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let day = try #require(DiaryDay.date("2026-12-10"))
        let store = WaterDayStore(day: day, userID: "user", defaults: defaults)
        #expect(store.entriesKey == "expcalc.water.user.entries.2026-12-10")
        #expect(store.goalKey == "expcalc.water.user.goal")
        try store.add(milliliters: 250, at: day)
        let first = try #require(try WaterDayStore.entries(forKey: store.entriesKey, defaults: defaults).first)
        try store.add(milliliters: 500, at: day)
        let data = try #require(defaults.data(forKey: store.entriesKey))
        let visible = WaterDaySummary(data: data, goal: 2_000) { $0 == first.id }
        #expect(visible.total == 500)
        #expect(visible.fraction == 0.25)
        let all = WaterDaySummary(data: data, goal: 0) { _ in false }
        #expect(all.fraction == 0)
        #expect(all.newestFirst.map(\.milliliters) == [500, 250])
        #expect(try store.remove(id: first.id))
        #expect(try !store.remove(id: first.id))
        let remaining = try WaterDayStore.entries(forKey: store.entriesKey, defaults: defaults)
        #expect(remaining.map(\.milliliters) == [500])
    }

    @Test func malformedStorageCannotBeOverwrittenByAddingWater() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = WaterDayStore(day: .now, userID: nil, defaults: defaults)
        let damaged = Data([0])
        defaults.set(damaged, forKey: store.entriesKey)
        #expect(throws: DecodingError.self) { try store.add(milliliters: 100, at: .now) }
        #expect(defaults.data(forKey: store.entriesKey) == damaged)
        #expect(WaterVolume.parse(" 99999 ") == 99_999)
        #expect(WaterVolume.parse("100000") == nil)
        #expect(WaterVolume.parse("0") == nil)
    }
}
