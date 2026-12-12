import Foundation

struct RecipeRepository: Sendable {
    let context: RepositoryContext

    func recipes() async throws -> [Recipe] {
        if context.replaying || context.session.userID == nil {
            let result: RecipesEnvelope = try await context.http.send("recipes")
            return result.recipes
        }
        let remote: RecipesEnvelope? = try await context.metricRead { try await context.http.send("recipes") }
        return try await OfflineRecipes.shared.list(api: context.storageClient, remote: remote?.recipes)
    }

    func createRecipe(_ draft: RecipeDraft) async throws -> Recipe {
        var normalized = draft
        normalized.name = ProductLimits.name(draft.name)
        guard normalized.name.count >= 2 else { throw APIError.invalidRequest }
        if !context.replaying, context.session.userID != nil {
            return try await OfflineRecipes.shared.create(normalized, api: context.storageClient)
        }
        let result: RecipeEnvelope = try await context.http.sendJSON("recipes", method: "POST", body: normalized)
        return result.recipe
    }
}

private struct RecipesEnvelope: Decodable { let recipes: [Recipe] }
private struct RecipeEnvelope: Decodable { let recipe: Recipe }
