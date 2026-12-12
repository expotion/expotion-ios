import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct GuestWaterTests {
    private let guest = "expcalc.water.guest.entries.2026-12-10"
    private let account = "expcalc.water.user.entries.2026-12-10"
    private let guestGoal = "expcalc.water.guest.goal"
    private let accountGoal = "expcalc.water.user.goal"

    @Test
    func retryAfterPartialCopyPreservesDistinctDrinksAndAccountGoal() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let existing = WaterEntry(milliliters: 500, hour: 9, minute: 10)
        let copied = WaterEntry(milliliters: 250, hour: 10, minute: 15)
        let additional = WaterEntry(milliliters: 250, hour: 10, minute: 15)
        defaults.set(try JSONEncoder().encode([existing, copied]), forKey: account)
        let original = try JSONEncoder().encode([copied, additional, additional])
        defaults.set(original, forKey: guest)
        defaults.set(original, forKey: "expcalc.water.guest2.entries.2026-12-10")
        defaults.set(1800, forKey: guestGoal)
        defaults.set(2300, forKey: accountGoal)

        try GuestWater.merge(guestID: "guest", userID: "user", defaults: defaults)
        try GuestWater.merge(guestID: "guest", userID: "user", defaults: defaults)
        let data = try #require(defaults.data(forKey: account))
        let entries = try JSONDecoder().decode([WaterEntry].self, from: data)
        #expect(entries.map(\.id) == [existing.id, copied.id, additional.id])
        #expect(defaults.integer(forKey: accountGoal) == 2300)
        #expect(defaults.object(forKey: guest) == nil)
        #expect(defaults.object(forKey: guestGoal) == nil)
        #expect(defaults.data(forKey: "expcalc.water.guest2.entries.2026-12-10") == original)
    }

    @Test
    func invalidDayLeavesBothDiariesIntactUntilRetry() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let second = "expcalc.water.guest.entries.2026-12-11"
        let damaged = "expcalc.water.user.entries.2026-12-11"
        let data = try JSONEncoder().encode([WaterEntry(milliliters: 100, hour: 8, minute: 0)])
        defaults.set(data, forKey: guest)
        defaults.set(data, forKey: second)
        defaults.set(Data([0]), forKey: damaged)
        defaults.set(1800, forKey: guestGoal)

        #expect(throws: DecodingError.self) {
            try GuestWater.merge(guestID: "guest", userID: "user", defaults: defaults)
        }
        #expect(defaults.data(forKey: guest) == data)
        #expect(defaults.data(forKey: second) == data)
        #expect(defaults.data(forKey: damaged) == Data([0]))
        #expect(defaults.object(forKey: account) == nil)
        #expect(defaults.integer(forKey: guestGoal) == 1800)

        defaults.removeObject(forKey: damaged)
        try GuestWater.merge(guestID: "guest", userID: "user", defaults: defaults)
        #expect(defaults.data(forKey: account) != nil)
        #expect(defaults.data(forKey: damaged) != nil)
        #expect(defaults.integer(forKey: accountGoal) == 1800)
        #expect(defaults.object(forKey: second) == nil)
    }
}
