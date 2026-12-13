import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct RecipeEditorModelTests {
    private actor Writer: RecipeCreating {
        private(set) var draft: RecipeDraft?

        func createRecipe(_ draft: RecipeDraft) async throws -> Recipe {
            self.draft = draft
            return Recipe(id: "saved", name: draft.name, finishedWeight: draft.finishedWeight ?? 0,
                          product: Product(id: "dish", name: draft.name), ingredients: [])
        }
    }

    private struct Lookup: MealProductLookup {
        func resolveBarcode(_ barcode: String) async throws -> Product? {
            Product(id: barcode, name: "Из каталога")
        }
    }

    @Test func inlineServingUpdatesTotalsAndReplacementKeepsMass() throws {
        let editor = RecipeEditorModel(recipes: Writer())
        let product = Product(id: "a", name: "Яйцо", caloriesPer100g: 150, proteinPer100g: 12, fatPer100g: 10, carbsPer100g: 1)
        editor.add(product)
        let id = try #require(editor.ingredients.first?.id)
        editor.ingredients[0].portion.select(ProductServing(key: "piece", quantity: 1, grams: 50))
        #expect(editor.rawWeight == 50)
        editor.ingredients[0].portion.input = "2,5"
        #expect(editor.rawWeight == 125)
        #expect(editor.totals?.calories == 187.5)
        editor.update(id: id, product: Product(id: "b", name: "Сыр"))
        #expect(editor.ingredients[0].portion.selected == nil)
        #expect(editor.rawWeight == 125)
        editor.ingredients[0].portion.input = ""
        #expect(editor.ingredients[0].weight == nil)
        #expect(!editor.canSave)
    }

    @Test func cookedWeightChangesNutritionAndIsStoredInDraft() async throws {
        let writer = Writer()
        let editor = RecipeEditorModel(recipes: writer)
        editor.setName("  Блюдо  ")
        editor.add(Product(id: "one", name: "Продукт", caloriesPer100g: 200,
                           proteinPer100g: 10, fatPer100g: 5, carbsPer100g: 20))
        #expect(!editor.canSave)
        editor.ingredients[0].portion.input = "150,5"
        #expect(editor.cookedWeight == 150.5)
        #expect(editor.totals?.calories == 301)
        editor.finishedWeight = "100"
        #expect(editor.nutritionPer100g?.calories == 301)
        let product = await editor.save()
        #expect(product?.name == "Блюдо")
        let draft = await writer.draft
        #expect(draft?.ingredients.first?.grams == 150.5)
        #expect(draft?.finishedWeight == 100)
        #expect(!editor.saving)
        editor.finishedWeight = "1"
        #expect(!editor.canSave)
        editor.remove(id: editor.ingredients[0].id)
        #expect(editor.ingredients.isEmpty)
    }

    @Test func ingredientChangesPreserveWeightAndUpdateSavedRecipe() async throws {
        let writer = Writer()
        let editor = RecipeEditorModel(recipes: writer)
        editor.setName("Суп")
        let first = Product(id: "a", name: "А", caloriesPer100g: 100, proteinPer100g: 6, fatPer100g: 4, carbsPer100g: 10)
        let second = Product(id: "b", name: "Б", caloriesPer100g: 200, proteinPer100g: 12, fatPer100g: 8, carbsPer100g: 20)
        editor.add(first)
        let id = try #require(editor.ingredients.first?.id)
        editor.update(id: id, product: first, grams: 125.5)
        let before = try #require(editor.totals)
        #expect(abs(before.calories - 125.5) < 0.000001)
        editor.update(id: id, product: second)
        #expect(editor.rawWeight == 125.5)
        let after = try #require(editor.totals)
        #expect(abs(after.calories - 251) < 0.000001)
        _ = await editor.save()
        let draft = await writer.draft
        #expect(draft?.ingredients.first?.productId == "b")
        #expect(draft?.ingredients.first?.grams == 125.5)
        editor.remove(id: id)
        editor.update(id: id, product: first)
        #expect(editor.ingredients.isEmpty)
    }

    @Test func resolvesOnlyCatalogProducts() async throws {
        let product = Product(id: "catalog:42", name: "Продукт", barcode: "42")
        let resolved = try await materializeMealProduct(product, products: Lookup())
        #expect(resolved.id == "42")
        let local = Product(id: "own", name: "Мой продукт", barcode: "42")
        let selected = try await materializeMealProduct(local, products: Lookup())
        #expect(selected == local)
    }
}
