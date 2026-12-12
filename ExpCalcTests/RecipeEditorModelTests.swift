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
        func searchProducts(query: String, limit: Int) async throws -> [Product] { [] }
        func resolveBarcode(_ barcode: String) async throws -> Product? {
            Product(id: barcode, name: "Из каталога")
        }
    }

    @Test func cookedWeightChangesNutritionAndIsStoredInDraft() async throws {
        let writer = Writer()
        let editor = RecipeEditorModel(recipes: writer)
        editor.setName("  Блюдо  ")
        editor.add(Product(id: "one", name: "Продукт", caloriesPer100g: 200,
                           proteinPer100g: 10, fatPer100g: 5, carbsPer100g: 20))
        #expect(!editor.canSave)
        editor.ingredients[0].grams = "150,5"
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
