import Foundation
import Testing
@testable import ExpCalc

struct ServingCacheTests {
    private let product = Product(id: "legacy", name: "Печенье")
    private let units = [
        ProductServing(key: "piece", quantity: 1, grams: 18),
        ProductServing(key: "package", quantity: 1, grams: 180)
    ]

    @Test func legacyUnitsFollowProductAcrossSearchAndDiary() async throws {
        let user = UUID().uuidString
        func open() -> DiaryCache { DiaryCache(userID: user, environment: "test") }
        let writer = open()
        let created = await writer.recordServings(product, requested: units)
        #expect(created.servings == units)
        await writer.signOut()
        #expect(await writer.resolveServings([product]) == [product])

        let cache = open()
        let otherUser = DiaryCache(userID: UUID().uuidString, environment: "test")
        let otherAPI = DiaryCache(userID: user, environment: "other")
        #expect(await otherUser.resolveServings([product]) == [product])
        #expect(await otherAPI.resolveServings([product]) == [product])
        let unrelated = Product(id: "different", name: product.name)
        #expect(await cache.resolveServings([product, unrelated]) == [created, unrelated])

        let entry = Entry(id: "one", grams: 36, date: "2026-12-12", product: product)
        let recorded = await cache.record(entry)
        #expect(recorded.product == created)
        let resolved = try await cache.resolve([entry], supportsMealTypes: true)
        #expect(resolved == [recorded])

        var server = product
        server.servings = [ProductServing(key: "piece", quantity: 1, grams: 22)]
        #expect(await cache.resolveServings([server]) == [server])
        #expect(await open().resolveServings([product]) == [product])
    }

    @Test func namedServingSurvivesPresetOnlyServer() async {
        let cache = DiaryCache(userID: nil, environment: "test")
        let custom = ProductServing(key: "custom:Моя миска", quantity: 1, grams: 75)
        var server = product
        server.servings = units
        let saved = await cache.recordServings(server, requested: units + [custom])
        #expect(saved.servings == units + [custom])
        #expect(await cache.resolveServings([server]) == [saved])
        server.servings = units + [ProductServing(key: custom.key, quantity: 1, grams: 120)]
        #expect(await cache.resolveServings([server]) == [server])
    }

    @Test func acceptedServerUnitsTakePriority() async {
        let cache = DiaryCache(userID: nil, environment: "test")
        var saved = product
        saved.servings = [ProductServing(key: "piece", quantity: 1, grams: 22)]
        #expect(await cache.recordServings(saved, requested: units) == saved)
        #expect(await cache.resolveServings([product]) == [product])
    }
}
