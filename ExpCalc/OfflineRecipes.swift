import Foundation
import CryptoKit

actor OfflineRecipes {
    static let shared = OfflineRecipes()

    private struct Pending: Codable {
        let local: Recipe
        var baseline: Set<String>?
    }

    private struct State: Codable {
        var remote: [Recipe] = []
        var queue: [Pending] = []
        var productIDs: [String: String] = [:]
    }

    private let directory: URL
    private var syncing = Set<URL>()
    private var states: [URL: State] = [:]

    init(directory: URL = .applicationSupportDirectory) { self.directory = directory }

    private func file(_ api: APIClient) -> URL {
        let key = SHA256.hash(data: Data("\(api.cacheEnvironment):\(api.userID ?? "")".utf8))
            .map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: "offline-recipes-v1-\(key).json")
    }

    private func read(_ api: APIClient) throws -> State {
        guard api.userID?.isEmpty == false else { throw APIError.invalidRequest }
        let url = file(api)
        if let state = states[url] { return state }
        let state = FileManager.default.fileExists(atPath: url.path)
            ? try JSONDecoder().decode(State.self, from: Data(contentsOf: url)) : State()
        states[url] = state
        return state
    }

    private func save(_ state: State, _ api: APIClient) throws {
        let url = file(api)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: url, options: [.atomic, .completeFileProtection])
        states[url] = state
    }

    func pendingCount(api: APIClient) -> Int {
        guard api.userID != nil else { return 0 }
        return (try? read(api).queue.count) ?? 1
    }

    func products(api: APIClient) -> [Product] {
        (try? read(api).queue.map { $0.local.product }) ?? []
    }

    func remoteID(_ id: String, api: APIClient) -> String? {
        try? read(api).productIDs[id]
    }

    func list(api: APIClient, remote: [Recipe]?) throws -> [Recipe] {
        var state = try read(api)
        if let remote {
            state.remote = remote
            try? save(state, api)
        }
        return state.queue.reversed().map(\.local) + state.remote
    }

    func create(_ draft: RecipeDraft, api: APIClient) async throws -> Recipe {
        let deferred = draft.ingredients.contains {
            $0.productId.hasPrefix("offline:") || $0.productId.hasPrefix("offline-recipe:")
        }
        var baseline: Set<String>?
        if !deferred, !(await OfflineStore.shared.isOffline(api: api)) {
            do {
                // Keep older identical recipes distinct if the POST response is lost.
                let before = try await api.onlineOnly.recipes()
                baseline = Set(before.map(\.id))
                let item = try await api.onlineOnly.createRecipe(draft)
                if var state = try? read(api) {
                    state.remote = [item] + before.filter { $0.id != item.id }
                    try? save(state, api)
                }
                await LocalCatalog.shared.store([item.product], api: api)
                return item
            } catch {
                guard !Task.isCancelled, ConnectionRegion.needsCheck(error) else { throw error }
                if case APIError.noReadyRoute = error { baseline = nil }
            }
        }
        let local = try await makeRecipe(draft, api: api)
        var state = try read(api)
        state.queue.append(Pending(local: local, baseline: baseline))
        try save(state, api)
        await LocalCatalog.shared.store([local.product], api: api)
        return local
    }

    private func makeRecipe(_ draft: RecipeDraft, api: APIClient) async throws -> Recipe {
        guard (1...50).contains(draft.ingredients.count) else { throw APIError.invalidRequest }
        let weight = draft.finishedWeight ?? draft.ingredients.reduce(0) { $0 + $1.grams }
        guard weight > 0, weight <= 100_000 else { throw APIError.invalidRequest }
        var ingredients: [Recipe.Ingredient] = []
        var totals = SIMD4<Double>.zero
        for line in draft.ingredients {
            guard line.grams > 0, line.grams <= 100_000,
                  let product = await OfflineStore.shared.product(id: line.productId, api: api),
                  let calories = ProductLimits.calories(product.caloriesPer100g),
                  let protein = ProductLimits.macro(product.proteinPer100g),
                  let fat = ProductLimits.macro(product.fatPer100g),
                  let carbs = ProductLimits.macro(product.carbsPer100g)
            else { throw APIError.invalidProductNutrition }
            totals += SIMD4(calories, protein, fat, carbs) * (line.grams / 100)
            ingredients.append(.init(id: UUID().uuidString, product: product, grams: line.grams))
        }
        let values = totals * (100 / weight)
        guard ProductLimits.validNutrition(calories: values.x, protein: values.y, fat: values.z, carbs: values.w)
        else { throw APIError.invalidProductNutrition }
        let id = "offline-recipe:" + UUID().uuidString
        let product = Product(id: id, name: draft.name, brand: "Домашнее блюдо", caloriesPer100g: values.x,
                              proteinPer100g: values.y, fatPer100g: values.z, carbsPer100g: values.w)
        return Recipe(id: id, name: draft.name, finishedWeight: weight, product: product, ingredients: ingredients)
    }

    private func resolvedDraft(_ recipe: Recipe, api: APIClient) async throws -> RecipeDraft {
        var lines: [RecipeDraft.Ingredient] = []
        for line in recipe.ingredients {
            var id = line.product.id
            if id.hasPrefix("offline-recipe:") {
                guard let mapped = remoteID(id, api: api) else { throw APIError.invalidRequest }
                id = mapped
            } else if id.hasPrefix("offline:") {
                guard let mapped = await OfflineStore.shared.product(id: id, api: api),
                      !mapped.id.hasPrefix("offline:") else { throw APIError.invalidRequest }
                id = mapped.id
            }
            lines.append(.init(productId: id, grams: line.grams))
        }
        return RecipeDraft(name: recipe.name, ingredients: lines, finishedWeight: recipe.finishedWeight)
    }

    // The server combines repeated ingredient IDs and can reorder them.
    private func matches(_ item: Recipe, _ draft: RecipeDraft) -> Bool {
        guard item.name == draft.name, let weight = draft.finishedWeight,
              abs(item.finishedWeight - weight) < 0.00001 else { return false }
        var grams = [String: Double]()
        for line in draft.ingredients { grams[line.productId, default: 0] += line.grams }
        for line in item.ingredients { grams[line.product.id, default: 0] -= line.grams }
        return grams.values.allSatisfy { abs($0) < 0.00001 }
    }

    func sync(api: APIClient) async {
        let key = file(api)
        guard pendingCount(api: api) > 0, syncing.insert(key).inserted else { return }
        defer { syncing.remove(key) }
        do {
            var remote = try await api.onlineOnly.recipes()
            while let pending = try read(api).queue.first {
                try Task.checkCancellation()
                let draft = try await resolvedDraft(pending.local, api: api)
                let recipe: Recipe
                if let before = pending.baseline,
                   let recovered = remote.first(where: { !before.contains($0.id) && matches($0, draft) }) {
                    recipe = recovered
                } else {
                    var state = try read(api)
                    state.queue[0].baseline = Set(remote.map(\.id))
                    try save(state, api)
                    recipe = try await api.onlineOnly.createRecipe(draft)
                    remote.insert(recipe, at: 0)
                }
                var state = try read(api)
                state.queue.removeFirst()
                state.remote.removeAll { $0.id == recipe.id }
                state.remote.insert(recipe, at: 0)
                state.productIDs[pending.local.product.id] = recipe.product.id
                try save(state, api)
                await LocalCatalog.shared.replace(id: pending.local.product.id, with: recipe.product, api: api)
            }
        } catch {
            // Keep the durable draft and pre-POST IDs for reconciliation after reconnect.
        }
    }
}
