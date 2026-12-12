import CryptoKit
import Foundation
import Testing
@testable import ExpCalc

struct StorageCompatibilityTests {
    private let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private let userID = UUID().uuidString

    @Test func readsPreRefactorQueuesInPlace() async throws {
        let api = APIClient(userID: userID)
        let key = SHA256.hash(data: Data("\(api.cacheEnvironment):\(userID)".utf8))
            .map { String(format: "%02x", $0) }.joined()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        // Intentionally independent of current encoders and file-name builders.
        let legacy = [
            "food": """
            {"creations":[{"product":{"id":"offline:1","name":"Рис"},"baseline":["known"]}],
             "changes":[],"products":{},"ids":{}}
            """,
            "metrics": """
            {"weights":[],"days":{},"daily":{},"pending":[{"change":{"removeWeight":{"_0":"offline-1"}}}],"ids":{}}
            """,
            "recipes": """
            {"remote":[],"queue":[{"local":{"id":"r","name":"Каша","finishedWeight":150,
             "product":{"id":"offline-recipe:r","name":"Каша"},"ingredients":[]}}],"productIDs":{}}
            """
        ]
        for (prefix, json) in legacy {
            try Data(json.utf8).write(to: directory.appending(path: "offline-\(prefix)-v1-\(key).json"))
        }
        let foods = OfflineStore(directory: directory)
        let recipes = OfflineRecipes(directory: directory)
        let metrics = OfflineMetrics(directory: directory)
        #expect(await foods.product(id: "offline:1", api: api)?.name == "Рис")
        #expect(await recipes.products(api: api).first?.name == "Каша")
        #expect(await metrics.pendingCount(api: api) == 1)
        let other = APIClient(userID: UUID().uuidString)
        #expect(await recipes.pendingCount(api: other) == 0)
        #expect(await metrics.pendingCount(api: other) == 0)
    }

    @Test func damagedSnapshotDoesNotBecomeAnEmptyQueue() throws {
        var persistence = AccountSnapshotStore<FoodMutationQueue>(directory: directory, prefix: "offline-food")
        let file = try persistence.file(APIClient(userID: userID))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let corrupted = Data("{".utf8)
        try corrupted.write(to: file)
        #expect(throws: DecodingError.self) {
            _ = try persistence.read(file, default: FoodMutationQueue())
        }
        #expect(try Data(contentsOf: file) == corrupted)
        try persistence.save(FoodMutationQueue(ids: ["local": "remote"]), to: file)
        var reopened = AccountSnapshotStore<FoodMutationQueue>(directory: directory, prefix: "offline-food")
        let recovered = try reopened.read(file, default: FoodMutationQueue())
        #expect(recovered.ids["local"] == "remote")
    }

    @Test func recipeRecoveryCombinesDuplicateIngredients() async throws {
        let rice = Product(id: "p", name: "Рис", caloriesPer100g: 100,
                           proteinPer100g: 2, fatPer100g: 1, carbsPer100g: 18)
        let draft = RecipeDraft(name: "Каша", ingredients: [
            .init(productId: rice.id, grams: 20), .init(productId: rice.id, grams: 80)
        ], finishedWeight: 200)
        let recipe = try await OfflineRecipeBuilder.make(draft) { _ in rice }
        #expect(recipe.product.caloriesPer100g == 50)
        let merged = RecipeDraft(name: "Каша", ingredients: [.init(productId: rice.id, grams: 100)], finishedWeight: 200)
        #expect(OfflineRecipeBuilder.matches(recipe, merged))
        var changed = merged
        changed.ingredients = [.init(productId: rice.id, grams: 110)]
        #expect(!OfflineRecipeBuilder.matches(recipe, changed))
    }
}
