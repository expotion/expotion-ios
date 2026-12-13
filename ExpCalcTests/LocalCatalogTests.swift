import Foundation
import Testing
@testable import ExpCalc

struct LocalCatalogTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let milk = Product(id: "milk", name: "Молоко", brand: "Ферма", barcode: "12345678", isMine: false)

    private struct Owner: StorageIdentity {
        let userID: String?
        let cacheEnvironment = "fixture"
    }

    @Test func mineIncludesUnusedCreationsAndIsAccountScoped() async {
        defer { try? FileManager.default.removeItem(at: directory) }
        let api = Owner(userID: "one")
        let cache = LocalCatalog(directory: directory)
        let dish = Product(id: "dish", name: "Каша", isMine: true, recipeId: "recipe")
        await cache.store([dish, milk], api: api)
        #expect(await cache.mine("", api: api) == [dish])
        #expect(await cache.mine("каШ", api: api) == [dish])
        #expect(await cache.mine("", api: Owner(userID: "two")).isEmpty)
        #expect(await cache.mine("молоко", api: api).isEmpty)
    }

    @Test func legacyResponsesRetryHistoryWithoutErasingKnownOwnership() async {
        defer { try? FileManager.default.removeItem(at: directory) }
        let api = Owner(userID: "one")
        let cache = LocalCatalog(directory: directory)
        let day = "2026-12-13"
        let legacy = Product(id: "dish", name: "Каша")
        let old = Entry(id: "old", grams: 100, date: "2019-01-01", product: legacy)
        let other = Entry(id: "other", grams: 50, date: day, product: milk)
        await cache.storeEntries([old, other], api: api, syncedThrough: day)
        let reopened = LocalCatalog(directory: directory)
        #expect(await reopened.historyStart(api: api, through: day) == CatalogCachePolicy.beginningOfHistory)
        let owned = Product(id: legacy.id, name: legacy.name, isMine: true, recipeId: "recipe")
        var refreshed = old
        refreshed.product = owned
        await reopened.storeEntries([refreshed, other], api: api, syncedThrough: day)
        #expect(await reopened.historyStart(api: api, through: day) == day)
        await reopened.store([legacy], api: api)
        #expect(await reopened.mine("", api: api) == [owned])
        await reopened.storeEntries([old], api: api, syncedThrough: day)
        #expect(await reopened.historyStart(api: api, through: day) == CatalogCachePolicy.beginningOfHistory)
        #expect(await reopened.mine("", api: api) == [owned])
    }

    @Test func emptyHistoryAdvancesOwnershipCursor() async {
        defer { try? FileManager.default.removeItem(at: directory) }
        let api = Owner(userID: "one")
        let cache = LocalCatalog(directory: directory)
        await cache.storeEntries([], api: api, syncedThrough: "2026-12-12")
        let reopened = LocalCatalog(directory: directory)
        #expect(await reopened.historyStart(api: api, through: "2026-12-13") == "2026-12-12")
    }

    @Test func durableHistoryIsIndependentOfTransientLimit() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let api = Owner(userID: "one")
        let cache = LocalCatalog(directory: directory)
        #expect(await cache.historyStart(api: api, through: "2026-12-12") == "0001-01-01")
        let entry = Entry(id: "a", grams: 100, date: "2019-01-01", product: milk)
        await cache.storeEntries([entry], api: api, syncedThrough: "2026-12-12")
        let viewed = (0...2_000).map { Product(id: "p\($0)", name: "Каша \($0)") }
        await cache.store(viewed, api: api)
        let reopened = LocalCatalog(directory: directory)
        #expect(await reopened.historyStart(api: api, through: "2026-12-13") == "2026-12-12")
        #expect(await reopened.search("", api: api) == [milk])
        #expect(await reopened.search("фЕр МоЛ", api: api) == [milk])
        #expect(await reopened.search("12345678", api: api) == [milk])
        #expect(await reopened.product(id: "p2000", api: api) == nil)
        #expect(await reopened.product(id: "p0", api: api) == viewed.first)
    }

    @Test func loweringLimitEvictsOldViewsAndBoundsFurtherWrites() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let api = APIClient(userID: UUID().uuidString)
        let cache = LocalCatalog(directory: directory)
        let entry = Entry(id: "row", grams: 100, date: "2020-01-01", product: milk)
        await cache.storeEntries([entry], api: api)
        let name = String(repeating: "Я", count: 1_000)
        let old = Product(id: "old", name: name)
        let recent = Product(id: "new", name: name)
        let latest = Product(id: "now", name: name)
        await cache.store([old], api: api)
        let limit = await cache.size(api: api) + 128
        await cache.store([recent], api: api)
        #expect(await cache.size(api: api) > limit)

        try await cache.setLimit(bytes: limit, api: api)
        #expect(await cache.size(api: api) <= limit)
        #expect(await cache.product(id: old.id, api: api) == nil)
        #expect(await cache.product(id: recent.id, api: api) == recent)
        #expect(await cache.search("", api: api) == [milk])

        let reopened = LocalCatalog(directory: directory)
        #expect(await reopened.limit(api: api) == limit)
        await reopened.store([latest], api: api)
        #expect(await reopened.size(api: api) <= limit)
        #expect(await reopened.product(id: recent.id, api: api) == nil)
        #expect(await reopened.product(id: latest.id, api: api) == latest)
        #expect(await reopened.search("", api: api) == [milk])
        try await reopened.setLimit(bytes: 0, api: api)
        await reopened.store([old], api: api)
        #expect(await reopened.size(api: api) > limit)
    }

    @Test func diaryCacheKeepsMostRecentEntryAtExactLimit() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let api = APIClient(userID: UUID().uuidString)
        let cache = LocalCatalog(directory: directory)
        let new = Entry(id: "new", grams: 100, date: "2026-12-12", product: milk)
        let old = Entry(id: "old", grams: 100, date: "2025-01-01",
                        product: Product(id: "catalog:old/item", name: "Сыр"))
        await cache.storeEntries([new], api: api, syncedThrough: new.date)
        let exact = await cache.size(api: api)
        try await cache.setLimit(bytes: exact, api: api)
        await cache.storeEntries([old], api: api)
        #expect(await cache.size(api: api) == exact)
        let reopened = LocalCatalog(directory: directory)
        #expect(await reopened.search("", api: api) == [milk])
        try await reopened.setLimit(bytes: 0, api: api)
        #expect(await reopened.historyStart(api: api, through: new.date) == "0001-01-01")
    }

    @Test func clearingCacheKeepsLimitScopedToAccount() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let api = APIClient(userID: UUID().uuidString)
        let other = APIClient(userID: UUID().uuidString)
        let cache = LocalCatalog(directory: directory)
        #expect(await cache.limit(api: api) == 0)
        try await cache.setLimit(bytes: 5_000_000, api: api)
        await cache.store([milk], api: api)
        try await cache.clear(api: api)
        let reopened = LocalCatalog(directory: directory)
        #expect(await reopened.size(api: api) == 0)
        #expect(await reopened.limit(api: api) == 5_000_000)
        #expect(await reopened.limit(api: other) == 0)
        try await reopened.setLimit(bytes: 0, api: api)
    }

    @Test func clearIsScopedToUserAndEnvironment() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = LocalCatalog(directory: directory)
        let api = APIClient(userID: "one")
        let other = APIClient(userID: "two")
        let alternate = APIClient(baseURL: URL(string: "https://fixture.invalid"), userID: "one")
        await cache.store([milk], api: api)
        #expect(await cache.size(api: api) > 0)
        #expect(await cache.search("мол", api: other).isEmpty)
        #expect(await cache.search("мол", api: alternate).isEmpty)
        #expect(await cache.search("мол", api: APIClient()).isEmpty)
        await cache.store([milk], api: other)
        try await cache.clear(api: api)
        try await cache.clear(api: api)
        #expect(await cache.size(api: api) == 0)
        #expect(await cache.search("мол", api: api).isEmpty)
        #expect(await cache.search("мол", api: other) == [milk])
    }

    @Test func synchronizingAnOfflineProductReplacesItsLocalID() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = LocalCatalog(directory: directory)
        let api = APIClient(userID: "one")
        let pending = Product(id: "offline:123", name: milk.name, barcode: milk.barcode)
        let catalog = Product(id: "catalog:12345678", name: milk.name, barcode: milk.barcode, catalog: true)
        await cache.storeEntries([Entry(id: "row", grams: 10, date: "2026-01-10", product: pending)], api: api)
        await cache.store([catalog], api: api)
        #expect(await cache.byBarcode("12345678", api: api) == pending)
        await cache.replace(id: pending.id, with: milk, api: api)
        #expect(await cache.product(id: pending.id, api: api) == nil)
        #expect(await cache.search("", api: api) == [milk])
        #expect(await cache.byBarcode("12345678", api: api) == milk)
    }
}
