import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct RecipeEditorModelTests {
    private actor Writer: RecipeWriting {
        private(set) var draft: RecipeDraft?
        private(set) var updatedID: String?

        func updateRecipe(id: String, draft: RecipeDraft) async throws -> Recipe {
            updatedID = id
            self.draft = draft
            return Recipe(id: id, name: draft.name, finishedWeight: draft.finishedWeight ?? 0,
                          product: Product(id: "dish", name: draft.name), ingredients: [])
        }

        func createRecipe(_ draft: RecipeDraft) async throws -> Recipe {
            self.draft = draft
            return Recipe(id: "saved", name: draft.name, finishedWeight: draft.finishedWeight ?? 0,
                          product: Product(id: "dish", name: draft.name), ingredients: [])
        }
    }

    private struct Lookup: MealProductLookup {
        func searchProducts(query: String, limit: Int) async throws -> [Product] { [] }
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
        let recipe = await editor.save()
        #expect(recipe?.product.name == "Блюдо")
        #expect(await writer.updatedID == nil)
        let draft = await writer.draft
        #expect(draft?.ingredients.first?.grams == 150.5)
        #expect(draft?.finishedWeight == 100)
        #expect(!editor.saving)
        editor.finishedWeight = "1"
        #expect(!editor.canSave)
        editor.remove(id: editor.ingredients[0].id)
        #expect(editor.ingredients.isEmpty)
    }

    @Test func editingPrefillsCompositionAndUpdatesOriginalRecipe() async throws {
        let writer = Writer()
        let ingredient = Product(id: "rice", name: "Рис", caloriesPer100g: 200,
                                 proteinPer100g: 10, fatPer100g: 5, carbsPer100g: 20)
        let dish = Product(id: "dish", name: "Гарнир")
        let recipe = Recipe(id: "original", name: dish.name, finishedWeight: 215.25, product: dish,
                            ingredients: [.init(id: "line", product: ingredient, grams: 100.5)])
        let editor = RecipeEditorModel(recipes: writer, recipe: recipe)
        #expect(editor.name == dish.name)
        #expect(editor.cookedWeight == 215.25)
        #expect(editor.rawWeight == 100.5)
        #expect(editor.canSave)
        editor.add(dish)
        #expect(editor.ingredients.count == 1)
        let id = try #require(editor.ingredients.first?.id)
        editor.update(id: id, product: dish, grams: 1)
        #expect(editor.ingredients.first?.product.id == "rice")
        #expect(editor.rawWeight == 100.5)
        editor.setName("Гарнир из риса")
        editor.ingredients[0].portion.input = "120,5"
        editor.finishedWeight = "250"
        let saved = await editor.save()
        #expect(await writer.updatedID == recipe.id)
        #expect(saved?.id == recipe.id)
        #expect(saved?.product.name == "Гарнир из риса")
        let draft = await writer.draft
        #expect(draft?.ingredients.first?.productId == "rice")
        #expect(draft?.ingredients.first?.grams == 120.5)
        #expect(draft?.finishedWeight == 250)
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

    @Test func pickerHidesStaleResultsAndResolvesOnlyCatalogProducts() async {
        let product = Product(id: "catalog:42", name: "Продукт", barcode: "42")
        let picker = MealProductPickerModel(products: Lookup(), initialQuery: " Продукт ", initialProducts: [product])
        #expect(picker.visibleResults == [product])
        picker.query = "Другая строка"
        #expect(picker.visibleResults.isEmpty)
        let resolved = await picker.select(product)
        #expect(resolved?.id == "42")
        let local = Product(id: "own", name: "Мой продукт", barcode: "42")
        let selected = await picker.select(local)
        #expect(selected == local)
        #expect(!picker.resolving)
    }
}
