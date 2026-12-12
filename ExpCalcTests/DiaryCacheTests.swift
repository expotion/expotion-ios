import Foundation
import Synchronization
import Testing
@testable import ExpCalc

struct DiaryCacheTests {
    private let day = "2026-12-12"
    private let entry = Entry(id: "one", grams: 100, date: "2026-12-12",
                              product: Product(id: "p", name: "Рис", caloriesPer100g: 130))

    @Test func relaunchIsolationEditsAndLogout() async throws {
        let user = UUID().uuidString
        func open() -> DiaryCache { DiaryCache(userID: user, environment: "test") }
        let cache = open()
        _ = try await cache.entries(day) { [entry] in [entry] }
        _ = try await cache.goals(day) { GoalSnapshot(daily: .standard, current: .standard) }
        let reopened = open()
        #expect(await reopened.cachedEntries(day) == [entry])
        #expect(await reopened.cachedGoals(day)?.daily == .standard)
        #expect(await reopened.cachedEntries("2026-12-11") == nil)
        #expect(await DiaryCache(userID: user, environment: "other").cachedEntries(day) == nil)
        #expect(await DiaryCache(userID: "different", environment: "test").cachedEntries(day) == nil)
        let updated = Entry(id: entry.id, grams: 50, date: day, product: entry.product)
        await reopened.change(day, id: entry.id, entry: updated)
        #expect(await open().cachedEntries(day) == [updated])
        await reopened.change(day, id: entry.id, entry: nil)
        #expect(await open().cachedEntries(day) == [])
        await reopened.change(day, id: entry.id, entry: entry)
        #expect(await open().cachedEntries(day) == [entry])
        await reopened.signOut()
        #expect(await open().cachedEntries(day) == nil)
        #expect(await reopened.cachedGoals(day) == nil)
    }

    @Test func sharedReadOfflineAndReconcile() async throws {
        let cache = DiaryCache(userID: UUID().uuidString, environment: "test")
        let calls = Mutex(0)
        @Sendable func fetch() async throws -> [Entry] {
            calls.withLock { $0 += 1 }
            try await Task.sleep(for: .milliseconds(50))
            return [entry]
        }
        async let diary = cache.entries(day, fetch: fetch)
        async let widget = cache.entries(day, fetch: fetch)
        _ = try await (diary, widget)
        #expect(calls.withLock { $0 } == 1)
        _ = try? await cache.entries(day) { throw URLError(.notConnectedToInternet) }
        #expect(await cache.cachedEntries(day) == [entry])
        _ = try await cache.entries(day) { [] }
        #expect(await cache.cachedEntries(day) == [])
        await cache.signOut()
    }

    @Test func staleFetchCannotRestoreDeletedEntry() async throws {
        let cache = DiaryCache(userID: UUID().uuidString, environment: "test")
        _ = try await cache.entries(day) { [entry] in [entry] }
        let (events, started) = AsyncStream<Void>.makeStream()
        let read = Task {
            try await cache.entries(day) { [entry] in
                started.finish()
                try? await Task.sleep(for: .seconds(1))
                return [entry]
            }
        }
        for await _ in events {}
        await cache.change(day, id: entry.id, entry: nil)
        _ = await read.result
        #expect(await cache.cachedEntries(day) == [])
        await cache.signOut()
    }
}
