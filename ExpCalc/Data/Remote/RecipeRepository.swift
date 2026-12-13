import Foundation

struct RecipeRepository: Sendable {
    let context: RepositoryContext

    func recipes() async throws -> [Recipe] {
        if context.replaying || context.session.userID == nil {
            let result: RecipesEnvelope = try await context.http.send("recipes")
            return result.recipes
        }
        let remote: RecipesEnvelope? = try await context.metricRead { try await context.http.send("recipes") }
        return try await OfflineRecipes.shared.list(api: context, remote: remote?.recipes)
    }

    func detail(for product: Product) async throws -> Recipe {
        struct Detail: Decodable {
            let recipe: Recipe?
            let isMine: Bool
        }
        let cache = OfflineRecipes.shared
        let id = await cache.remoteID(product.id, api: context) ?? product.id
        let offline = await context.isOffline
        if id.hasPrefix("offline-recipe:") || offline {
            guard let cached = try await cache.cached(productID: id, api: context) else {
                throw APIError.failed(status: 404, message: "Для загрузки состава нужно подключение.")
            }
            return cached
        }
        let response: Detail = try await context.http.send("recipes", query: [.init(name: "productId", value: id)])
        guard let recipe = response.recipe, recipe.product.id == id else { throw APIError.invalidResponse }
        var item = recipe.product
        item.isMine = response.isMine
        item.recipeId = recipe.id
        let detail = Recipe(id: recipe.id, name: recipe.name, finishedWeight: recipe.finishedWeight,
                            product: item, ingredients: recipe.ingredients)
        if response.isMine { try? await cache.remember(detail, api: context) }
        return detail
    }

    func updateRecipe(id: String, draft: RecipeDraft) async throws -> Recipe {
        struct Update: Encodable {
            let id: String
            let name: String
            let ingredients: [RecipeDraft.Ingredient]
            let finishedWeight: Double?
        }
        let recipe: Recipe
        if id.hasPrefix("offline-recipe:") {
            recipe = try await OfflineRecipes.shared.editPending(id: id, draft: draft, api: context)
        } else {
            let body = Update(id: id, name: ProductLimits.name(draft.name), ingredients: draft.ingredients,
                              finishedWeight: draft.finishedWeight)
            let result: RecipeEnvelope = try await context.http.sendJSON("recipes", method: "PATCH", body: body)
            guard result.recipe.id == id else { throw APIError.invalidResponse }
            recipe = result.recipe
            try? await OfflineRecipes.shared.remember(recipe, api: context)
        }
        await LocalCatalog.shared.replace(id: recipe.product.id, with: recipe.product, api: context)
        return recipe
    }

    func createRecipe(_ draft: RecipeDraft) async throws -> Recipe {
        var normalized = draft
        normalized.name = ProductLimits.name(draft.name)
        guard normalized.name.count >= 2 else { throw APIError.invalidRequest }
        if !context.replaying, context.session.userID != nil {
            return try await OfflineRecipes.shared.create(normalized, api: context)
        }
        let result: RecipeEnvelope = try await context.http.sendJSON("recipes", method: "POST", body: normalized)
        return result.recipe
    }
}

private struct RecipesEnvelope: Decodable { let recipes: [Recipe] }
private struct RecipeEnvelope: Decodable { let recipe: Recipe }
