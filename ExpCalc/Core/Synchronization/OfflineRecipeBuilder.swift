import Foundation

enum OfflineRecipeBuilder {
    private static let ingredientCount = 1...50
    private static let maximumGrams: Double = 100_000
    private static let weightTolerance = 0.00001

    static func make(_ draft: RecipeDraft, productForID: @Sendable (String) async -> Product?) async throws -> Recipe {
        guard ingredientCount.contains(draft.ingredients.count) else { throw APIError.invalidRequest }
        let weight = draft.finishedWeight ?? draft.ingredients.reduce(0) { $0 + $1.grams }
        guard weight > 0, weight <= maximumGrams else { throw APIError.invalidRequest }
        var ingredients: [Recipe.Ingredient] = []
        var totals = SIMD4<Double>.zero
        for line in draft.ingredients {
            guard line.grams > 0, line.grams <= maximumGrams,
                  let product = await productForID(line.productId),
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
                              proteinPer100g: values.y, fatPer100g: values.z, carbsPer100g: values.w,
                              isMine: true, recipeId: id)
        return Recipe(id: id, name: draft.name, finishedWeight: weight, product: product, ingredients: ingredients)
    }

    // The server combines repeated ingredient IDs and can reorder them.
    static func matches(_ item: Recipe, _ draft: RecipeDraft) -> Bool {
        guard item.name == draft.name, let weight = draft.finishedWeight,
              abs(item.finishedWeight - weight) < weightTolerance else { return false }
        var grams = [String: Double]()
        for line in draft.ingredients { grams[line.productId, default: 0] += line.grams }
        for line in item.ingredients { grams[line.product.id, default: 0] -= line.grams }
        return grams.values.allSatisfy { abs($0) < weightTolerance }
    }
}
