import Foundation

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

    private var snapshots: AccountSnapshotStore<State>
    private var syncing = Set<URL>()

    func retire(_ api: any StorageIdentity) throws {
        try snapshots.retire(api)
    }

    init(directory: URL = .applicationSupportDirectory) {
        snapshots = AccountSnapshotStore(directory: directory, prefix: "offline-recipes")
    }

    private func read(_ api: any StorageIdentity) throws -> State {
        let file = try snapshots.file(api)
        return try snapshots.read(file, default: State())
    }

    private func save(_ state: State, _ api: any StorageIdentity) throws {
        let file = try snapshots.file(api)
        try snapshots.save(state, to: file)
    }

    func pendingCount(api: any StorageIdentity) -> Int {
        guard api.userID != nil else { return 0 }
        return (try? read(api).queue.count) ?? 1
    }

    func products(api: any StorageIdentity) -> [Product] {
        (try? read(api).queue.map { $0.local.product }) ?? []
    }

    func remoteID(_ id: String, api: any StorageIdentity) -> String? {
        try? read(api).productIDs[id]
    }

    func list(api: any StorageIdentity, remote: [Recipe]?) throws -> [Recipe] {
        var state = try read(api)
        if let remote {
            state.remote = remote
            try? save(state, api)
        }
        return state.queue.reversed().map(\.local) + state.remote
    }

    func cached(productID: String, api: any StorageIdentity) throws -> Recipe? {
        let state = try read(api)
        let id = state.productIDs[productID] ?? productID
        return state.queue.first { $0.local.product.id == id }?.local
            ?? state.remote.first { $0.product.id == id }
    }

    func remember(_ recipe: Recipe, api: any StorageIdentity) throws {
        var state = try read(api)
        state.remote.removeAll { $0.id == recipe.id }
        state.remote.insert(recipe, at: 0)
        try save(state, api)
    }

    func editPending(id: String, draft: RecipeDraft, api: any DiaryStorage) async throws -> Recipe {
        let updated = try await OfflineRecipeBuilder.make(draft) { productID in
            await OfflineStore.shared.product(id: productID, api: api)
        }
        let file = try snapshots.file(api)
        var state = try read(api)
        guard !syncing.contains(file), let index = state.queue.firstIndex(where: { $0.local.id == id }),
              state.queue[index].baseline == nil else {
            throw APIError.failed(status: 409, message: L("Дождитесь синхронизации блюда и откройте его снова."))
        }
        let original = state.queue[index].local
        let product = Product(id: original.product.id, name: updated.name, brand: updated.product.brand,
                              caloriesPer100g: updated.product.caloriesPer100g, proteinPer100g: updated.product.proteinPer100g,
                              fatPer100g: updated.product.fatPer100g, carbsPer100g: updated.product.carbsPer100g,
                              isMine: true, recipeId: id)
        let recipe = Recipe(id: id, name: updated.name, finishedWeight: updated.finishedWeight,
                            product: product, ingredients: updated.ingredients)
        state.queue[index] = Pending(local: recipe)
        try save(state, api)
        return recipe
    }

    func create(_ draft: RecipeDraft, api: some RecipeSyncScope) async throws -> Recipe {
        let deferred = draft.ingredients.contains {
            $0.productId.hasPrefix("offline:") || $0.productId.hasPrefix("offline-recipe:")
        }
        var baseline: Set<String>?
        if !deferred, !(await OfflineStore.shared.isOffline(api: api)) {
            do {
                // Keep older identical recipes distinct if the POST response is lost.
                let before = try await api.onlineOnly.recipeRepository.recipes()
                baseline = Set(before.map(\.id))
                let item = try await api.onlineOnly.recipeRepository.createRecipe(draft)
                if var state = try? read(api) {
                    state.remote = [item] + before.filter { $0.id != item.id }
                    try? save(state, api)
                }
                await LocalCatalog.shared.store([item.product], api: api)
                return item
            } catch {
                guard !Task.isCancelled, HTTPPolicy.needsCheck(error) else { throw error }
                if case APIError.noReadyRoute = error { baseline = nil }
            }
        }
        let local = try await OfflineRecipeBuilder.make(draft) { id in
            await OfflineStore.shared.product(id: id, api: api)
        }
        var state = try read(api)
        state.queue.append(Pending(local: local, baseline: baseline))
        try save(state, api)
        await LocalCatalog.shared.store([local.product], api: api)
        return local
    }

    private func resolvedDraft(_ recipe: Recipe, api: any DiaryStorage) async throws -> RecipeDraft {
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

    func sync(api: some RecipeSyncScope) async {
        guard let key = try? snapshots.file(api), pendingCount(api: api) > 0,
              syncing.insert(key).inserted else { return }
        defer { syncing.remove(key) }
        do {
            var remote = try await api.onlineOnly.recipeRepository.recipes()
            while let pending = try read(api).queue.first {
                try Task.checkCancellation()
                let draft = try await resolvedDraft(pending.local, api: api)
                let recipe: Recipe
                if let before = pending.baseline,
                   let recovered = remote.first(where: { !before.contains($0.id) && OfflineRecipeBuilder.matches($0, draft) }) {
                    recipe = recovered
                } else {
                    var state = try read(api)
                    state.queue[0].baseline = Set(remote.map(\.id))
                    try save(state, api)
                    recipe = try await api.onlineOnly.recipeRepository.createRecipe(draft)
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
