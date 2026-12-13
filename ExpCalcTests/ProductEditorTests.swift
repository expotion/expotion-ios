import Testing
@testable import ExpCalc

struct ProductEditorTests {
    private let label = LabelNutrition(calories: 100, protein: 10, fat: 4, carbs: 6)

    @Test func manualEntriesSurviveScanAndReplaceInferredValue() {
        var form = ProductEditorForm(name: "  Творог  ")
        form.updateNutrition(.protein, text: "10")
        form.updateNutrition(.carbs, text: "6")
        form.updateNutrition(.fat, text: "4")
        #expect(form.inferredField == .energy)
        #expect(form.draft?.caloriesPer100g == 100)
        form.applyLabel(LabelNutrition(calories: 95, protein: 15))
        #expect(form.inferredField == nil)
        #expect(form.draft?.proteinPer100g == 10)
        #expect(form.draft?.caloriesPer100g == 95)
        #expect(form.draft?.name == "Творог")
        form.updateNutrition(.fat, text: String(repeating: "0", count: 25))
        #expect(form.draft == nil)
        #expect(form.nutritionValidationMessage != nil)
        form.updateNutrition(.fat, text: "3,5")
        #expect(form.draft?.fatPer100g == 3.5)
    }

    @Test func invalidServingsAndLateEventsAfterRemoval() {
        var form = ProductEditorForm(name: "Хлеб", label: label)
        form.servings = [
            ServingField(id: "one", grams: "50", customName: "Ломтик"),
            ServingField(id: "two", grams: "25", customName: " ломтик ")
        ]
        #expect(form.hasDuplicateUnit)
        #expect(form.draft == nil)
        form.servings.removeLast()
        form.updateServingName(id: "two", text: "Запоздалый ввод")
        #expect(form.draft?.servings?.first?.customName == "Ломтик")
        form.updateServingName(id: "one", text: "Батон\nчик")
        #expect(form.draft?.servings?.first?.customName == "Батончик")
        form.servings[0].grams = "100001"
        #expect(form.draft == nil)
    }

    @Test func productCopyPreservesServingsAndClearsBarcode() {
        let unit = ProductServing(key: "each", quantity: 2, grams: 120)
        let product = Product(
            id: "p", name: "Яйцо", barcode: "12345678",
            caloriesPer100g: 100, proteinPer100g: 10, fatPer100g: 4, carbsPer100g: 6,
            serving: unit, servings: [unit]
        )
        var form = ProductEditorForm(copyFrom: product)
        #expect(form.draft?.copyOf == "p")
        #expect(form.draft?.barcode == nil)
        #expect(form.draft?.servings == [ProductServing(key: "piece", quantity: 1, grams: 60)])
        form.servings.removeAll()
        #expect(form.draft?.servings == [])
    }

    @MainActor
    @Test func editingPreservesIdentityBarcodeAndUpdatesCustomServings() async throws {
        let unit = ProductServing(key: "custom:Плитка", quantity: 1, grams: 80)
        let product = Product(
            id: "own", name: "Шоколад", brand: "Какао", barcode: "12345678",
            caloriesPer100g: 525, proteinPer100g: 7, fatPer100g: 30, carbsPer100g: 50,
            serving: unit, servings: [unit], isMine: true
        )
        let service = ProductEditorFixture()
        let editor = ProductEditorModel(form: ProductEditorForm(editing: product),
                                       writer: service, estimator: service, resolver: service)
        let initial = try #require(editor.form.draft)
        #expect(initial.copyOf == nil)
        #expect(initial.brand == product.brand)
        #expect(initial.barcode == product.barcode)
        #expect(initial.servings == [unit])
        editor.form.name = "Тёмный шоколад"
        editor.form.barcode = "87654321"
        editor.form.updateNutrition(.energy, text: "515,5")
        editor.form.updateServingName(id: unit.key, text: "Долька")
        editor.form.servings[0].grams = "12,5"
        let saved = await editor.save()
        #expect(saved?.id == product.id)
        #expect(saved?.name == "Тёмный шоколад")
        #expect(saved?.barcode == "87654321")
        #expect(saved?.caloriesPer100g == 515.5)
        #expect(saved?.servings == [ProductServing(key: "custom:Долька", quantity: 1, grams: 12.5)])
        #expect(product.servings == [unit])
    }

    @Test func deletingLastServingSendsAnExplicitEmptyList() throws {
        let product = Product(
            id: "own", name: "Хлеб", brand: "Пекарня", barcode: "12345678",
            caloriesPer100g: 100, proteinPer100g: 10, fatPer100g: 4, carbsPer100g: 6,
            servings: [ProductServing(key: "slice", quantity: 1, grams: 20)], isMine: true
        )
        var form = ProductEditorForm(editing: product)
        form.brand = ""
        form.barcode = ""
        form.servings.removeAll()
        let draft = try #require(form.draft)
        #expect(draft.servings == [])
        #expect(draft.brand == nil)
        #expect(draft.barcode == nil)
        #expect(draft.copyOf == nil)
    }

    @Test func switchingUnitsPreservesMass() {
        var selection = PortionSelection(grams: "90")
        let piece = ProductServing(key: "piece", quantity: 2, grams: 120)
        selection.applyServing(piece)
        #expect(foodNumber(selection.grams) == 1.5)
        #expect(selection.amount == 90)
        selection.resetServing()
        #expect(selection.selectedServing == nil)
        #expect(selection.amount == 90)
    }

    @MainActor
    @Test func saveRequiresValidDraftAndUsesInjectedWriter() async {
        let service = ProductEditorFixture()
        let model = ProductEditorModel(form: ProductEditorForm(name: "Хлеб"), writer: service, estimator: service, resolver: service)
        let rejected = await model.save()
        #expect(rejected == nil)
        await model.estimate()
        let created = await model.save()
        #expect(created?.name == "Хлеб")
        #expect(created?.caloriesPer100g == 202)
        #expect(model.failure == nil)
        #expect(!model.saving && !model.estimating)
    }
}

private struct ProductEditorFixture: ProductDraftSaving, ProductNutritionEstimating, BarcodeResolving {
    func resolveBarcode(_ barcode: String) async throws -> Product? { nil }

    func createProduct(_ draft: ProductDraft) async throws -> Product {
        Product(id: "created", name: draft.name, caloriesPer100g: draft.caloriesPer100g)
    }

    func updateProduct(id: String, draft: ProductDraft) async throws -> Product {
        Product(id: id, name: draft.name, barcode: draft.barcode,
                caloriesPer100g: draft.caloriesPer100g, servings: draft.servings, isMine: true)
    }

    func estimateProduct(name: String, brand: String?) async throws -> ProductEstimate {
        ProductEstimate(name: name, brand: brand, caloriesPer100g: 202, proteinPer100g: 6,
                        fatPer100g: 2, carbsPer100g: 40, confidence: "high", notes: nil)
    }
}
