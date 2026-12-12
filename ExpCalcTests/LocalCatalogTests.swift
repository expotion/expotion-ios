import Foundation
import Testing
@testable import ExpCalc

struct LocalCatalogTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let milk = Product(id: "milk", name: "Молоко", brand: "Ферма", barcode: "12345678")

    @Test func durableHistoryIsIndependentOfTransientLimit() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let api = APIClient(userID: "one")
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
