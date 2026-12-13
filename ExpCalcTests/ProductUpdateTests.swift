import Foundation
import Testing
@testable import ExpCalc

struct ProductUpdateTests {
    private let draft = ProductDraft(name: "Рис", caloriesPer100g: 140, proteinPer100g: 3, fatPer100g: 2, carbsPer100g: 24)

    @Test func patchCanClearOptionalFields() throws {
        let data = try JSONEncoder().encode(ProductUpdate(id: "owned", draft: draft))
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["id"] as? String == "owned")
        #expect(json["barcode"] is NSNull)
        #expect(json["brand"] is NSNull)
        #expect((json["servings"] as? [Any])?.isEmpty == true)
        #expect(json["name"] as? String == draft.name)
    }

    @Test func offlineEditKeepsOneProductAndChangesQueuedPortionAfterRestart() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let api = APIClient(userID: UUID().uuidString)
        let store = OfflineStore(directory: directory)
        let product = try await store.create(draft, api: api)
        let date = "2026-12-10"
        let entry = try await store.insert(productID: product.id, grams: 125, date: date, meal: .lunch, api: api)
        var updated = draft
        updated.caloriesPer100g = 200
        updated.servings = [ProductServing(key: "portion", quantity: 1, grams: 65)]
        _ = try await store.editPendingProduct(id: product.id, draft: updated, api: api)
        let fresh = OfflineStore(directory: directory)
        let state = try await fresh.read(api)
        #expect(state.creations.count == 1)
        #expect(state.creations.first?.draft?.servings == updated.servings)
        let rows = try await fresh.merged([], from: date, to: date, api: api)
        let row = try #require(rows.first)
        #expect(row.product.id == product.id && row.id == entry.id)
        #expect(row.mealType == .lunch && row.grams == 125)
        #expect(row.product.diaryNutrient(\.caloriesPer100g, grams: row.grams) == 250)
    }

    @Test func updatesEverySavedDayWithoutReplacingTheEntry() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let id = UUID().uuidString
        func open() -> DiaryCache { DiaryCache(userID: id, environment: "test", directory: directory) }
        let cache = open()
        let days = ["2026-12-11", "2026-12-12"]
        let old = Product(id: "dish", name: "Блюдо", caloriesPer100g: 100, isMine: true, recipeId: "recipe")
        for day in days {
            let item = Entry(id: day, grams: 150, date: day, product: old, mealType: .breakfast)
            _ = try await cache.entries(day) { [item] }
        }
        var changed = old
        changed.caloriesPer100g = 210
        await cache.replaceProduct(changed)
        let reopened = open()
        for day in days {
            let rows = await reopened.cachedEntries(day)
            #expect(rows == [Entry(id: day, grams: 150, date: day, product: changed, mealType: .breakfast)])
        }
    }
}
