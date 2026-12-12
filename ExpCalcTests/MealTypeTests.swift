import Foundation
import Testing
@testable import ExpCalc

struct MealTypeTests {
    private let entry = Entry(id: "one", grams: 100, date: "2026-12-12",
                              product: Product(id: "p", name: "Рис", caloriesPer100g: 130))

    @Test func localMealBoundariesAndExplicitChoice() throws {
        var item = entry
        #expect(item.resolvedMeal == nil)
        let boundaries: [(Int, Int, MealType)] = [
            (0, 0, .snack), (3, 59, .snack),
            (4, 0, .breakfast), (11, 59, .breakfast),
            (12, 0, .lunch), (16, 59, .lunch),
            (17, 0, .dinner), (21, 59, .dinner),
            (22, 0, .snack), (23, 59, .snack)
        ]
        for (hour, minute, expected) in boundaries {
            let time = try #require(Calendar.current.date(from: DateComponents(
                year: 2026, month: 12, day: 12, hour: hour, minute: minute
            )))
            #expect(MealType.inferred(at: time) == expected)
            item.createdAt = time.ISO8601Format()
            #expect(item.resolvedMeal == expected)
            item.createdAt = time.ISO8601Format(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
            #expect(item.resolvedMeal == expected)
        }
        item.mealType = .breakfast
        #expect(item.resolvedMeal == .breakfast)
        item.mealType = nil
        item.createdAt = "unknown"
        #expect(item.resolvedMeal == nil)
    }

    @Test func legacyCreateEditMoveAndServerUpgrade() async throws {
        let user = UUID().uuidString
        func open() -> DiaryCache { DiaryCache(userID: user, environment: "test") }
        let cache = open()
        _ = try await cache.entries(entry.date) { [] }
        let added = await cache.record(entry, assigned: .breakfast)
        #expect(added.mealType == .breakfast)
        let edited = Entry(id: entry.id, grams: 200, date: entry.date, product: entry.product)
        let updated = await cache.record(edited)
        #expect(updated.mealType == .breakfast)
        let moved = try await cache.moveLocally(added, to: .snack)
        #expect(moved.grams == 200)
        #expect(moved.mealType == .snack)

        let reopened = open()
        #expect(await reopened.cachedEntries(entry.date) == [moved])
        let oldRows = try await reopened.resolve([edited], supportsMealTypes: false)
        #expect(oldRows == [moved])
        let other = DiaryCache(userID: user, environment: "other")
        let unrelated = try await other.resolve([edited], supportsMealTypes: false)
        #expect(unrelated == [edited])
        var server = edited
        server.mealType = .dinner
        let rows = try await reopened.resolve([server], supportsMealTypes: true)
        #expect(rows == [server])
        #expect(await reopened.supportsMealTypes == true)
        let cleared = try await open().resolve([edited], supportsMealTypes: true)
        #expect(cleared == [edited])
        await reopened.signOut()
    }
}
