import Foundation
import Observation

protocol RecipeCreating: Sendable {
    func createRecipe(_ draft: RecipeDraft) async throws -> Recipe
}

extension RecipeRepository: RecipeCreating {}

@MainActor @Observable
final class RecipeEditorModel {
    static let maximumIngredients = 50
    private let recipes: any RecipeCreating
    private(set) var name = ""
    var ingredients: [Ingredient] = []
    var finishedWeight = ""
    private(set) var saving = false
    private(set) var error: String?

    init(recipes: any RecipeCreating) {
        self.recipes = recipes
    }

    var canAddIngredient: Bool { ingredients.count < Self.maximumIngredients }

    func setName(_ value: String) {
        name = ProductLimits.limitInput(value, maximumLength: ProductLimits.maxNameLength)
    }

    func add(_ product: Product) {
        guard canAddIngredient else { return }
        ingredients.append(Ingredient(product: product))
    }

    func update(id: UUID, product: Product, grams: Double? = nil) {
        guard let index = ingredients.firstIndex(where: { $0.id == id }) else { return }
        let mass = grams ?? ingredients[index].weight
        ingredients[index].product = product
        // Serving sizes belong to the previous product. Carry only the mass across.
        ingredients[index].portion = QuickPortionDraft(input: mass.map {
            $0.formatted(.number.grouping(.never).precision(.fractionLength(0...6)))
        } ?? "")
        error = nil
    }

    func remove(id: UUID) {
        ingredients.removeAll { $0.id == id }
    }

    struct Ingredient: Identifiable {
        let id = UUID()
        var product: Product
        var portion = QuickPortionDraft()

        var weight: Double? { portion.grams }

        var nutrition: RecipeNutrition? {
            guard let calories = ProductLimits.calories(product.caloriesPer100g),
                  let protein = ProductLimits.macro(product.proteinPer100g),
                  let fat = ProductLimits.macro(product.fatPer100g),
                  let carbs = ProductLimits.macro(product.carbsPer100g)
            else { return nil }
            return RecipeNutrition(calories: calories, protein: protein, fat: fat, carbs: carbs)
                .scaled(by: (weight ?? 0) / 100)
        }
    }

    var rawWeight: Double { ingredients.compactMap(\.weight).reduce(0, +) }

    var cookedWeight: Double? {
        finishedWeight.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? recipeWeight(String(rawWeight)) : recipeWeight(finishedWeight)
    }

    var canSave: Bool {
        ProductLimits.name(name).count >= 2
            && !ingredients.isEmpty && ingredients.allSatisfy { $0.weight != nil && $0.nutrition != nil }
            && nutritionPer100g?.isValidPer100g == true && !saving
    }

    var totals: RecipeNutrition? {
        let nutrition = ingredients.compactMap(\.nutrition)
        guard !nutrition.isEmpty, nutrition.count == ingredients.count else { return nil }
        return nutrition.reduce(RecipeNutrition(), +)
    }

    var nutritionPer100g: RecipeNutrition? {
        guard let cookedWeight, let totals else { return nil }
        return totals.scaled(by: 100 / cookedWeight)
    }

    func save() async -> Product? {
        guard canSave, let cookedWeight else { return nil }
        saving = true
        defer { saving = false }
        error = nil
        do {
            let selected = ingredients.compactMap { ingredient in
                ingredient.weight.map { RecipeDraft.Ingredient(productId: ingredient.product.id, grams: $0) }
            }
            let recipe = try await recipes.createRecipe(RecipeDraft(
                name: ProductLimits.name(name),
                ingredients: selected,
                finishedWeight: cookedWeight
            ))
            return recipe.product
        } catch {
            self.error = ConnectionRegion.inlineMessage(for: error)
            return nil
        }
    }
}

struct RecipeNutrition {
    var calories = 0.0
    var protein = 0.0
    var fat = 0.0
    var carbs = 0.0

    var isValidPer100g: Bool {
        ProductLimits.validNutrition(calories: calories, protein: protein, fat: fat, carbs: carbs)
    }

    static func + (left: Self, right: Self) -> Self {
        Self(calories: left.calories + right.calories, protein: left.protein + right.protein,
             fat: left.fat + right.fat, carbs: left.carbs + right.carbs)
    }

    func scaled(by factor: Double) -> Self {
        Self(calories: calories * factor, protein: protein * factor, fat: fat * factor, carbs: carbs * factor)
    }
}

private func recipeWeight(_ input: String) -> Double? {
    let maximumWeightInGrams = 100_000.0
    guard let grams = DiaryDay.number(input),
          grams.isFinite, grams > 0, grams <= maximumWeightInGrams else { return nil }
    return grams
}
