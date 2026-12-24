import ExpotionDesign
import SwiftUI

struct RecipeEditorView: View {
    private let api: APIClient
    private let day: String
    private let onSaved: (Recipe) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var model: RecipeEditorModel
    @State private var selection: Selection?

    private struct Selection: Identifiable {
        let id = UUID()
        var ingredient: RecipeEditorModel.Ingredient?
        var editing = false
    }

    init(api: APIClient, day: String = DiaryDay.key(.now), initialName: String = "", onCreated: @escaping (Product) -> Void) {
        self.api = api
        self.day = day
        let editor = RecipeEditorModel(recipes: api.recipeRepository)
        editor.setName(initialName)
        _model = State(initialValue: editor)
        onSaved = { onCreated($0.product) }
    }

    init(api: APIClient, day: String = DiaryDay.key(.now), recipe: Recipe, onUpdated: @escaping (Recipe) -> Void) {
        self.api = api
        self.day = day
        _model = State(initialValue: RecipeEditorModel(recipes: api.recipeRepository, recipe: recipe))
        onSaved = onUpdated
    }

    var body: some View {
        MealPopup(title: model.isEditing ? L("Редактировать блюдо") : L("Новое блюдо"),
                  subtitle: L("Состав, вес и КБЖУ"), close: { if !model.saving { dismiss() } }, closeID: "recipe.close") {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Название блюда")).expFont(.subheadline).foregroundStyle(.secondary)
                    TextField(L("Рагу из лосося"), text: Binding(
                        get: { model.name },
                        set: model.setName
                    ))
                    .accessibilityIdentifier("recipe.name")
                    .expInputSurface()
                }
                ingredientsSection
                weightSection
                if let per100g = model.nutritionPer100g, let totals = model.totals {
                    if per100g.isValidPer100g {
                        nutritionSummary(totals, per100g: per100g)
                    } else {
                        Text(L("Проверь вес готового блюда. %@", APIError.invalidProductNutrition.localizedDescription))
                            .expFont(.footnote).foregroundStyle(.red)
                    }
                }
                if let error = model.error { Label(error, fixedSymbol: "exclamationmark.circle").foregroundStyle(.red) }
                ExpPrimaryButton(title: model.saving ? L("Сохраняем…") : (model.isEditing ? L("Сохранить") : L("Создать блюдо"))) {
                    Task { await save() }
                }
                .disabled(!model.canSave)
                .accessibilityIdentifier("recipe.save")
            }
            .disabled(model.saving)
            .submitLabel(.return)
            .onSubmit { Task { await save() } }
        }
        .background(FoodSurface.canvas.ignoresSafeArea())
        .sheet(item: $selection) { item in
            if item.editing, let ingredient = item.ingredient {
                FoodAmountForm(product: ingredient.product, title: L("Порция"), buttonTitle: L("Готово"),
                               initialGrams: ingredient.weight, showsMealPicker: false,
                               diary: PortionDiary(api: api, day: day), onClose: { selection = nil }) { product, grams, _ in
                    model.update(id: ingredient.id, product: product, grams: grams)
                    selection = nil
                }
                .presentationBackground(ExpCalcStyle.canvas)
            } else {
                AddFoodView(api: api, day: day, productSearch: .ingredient,
                            initialQuery: item.ingredient?.product.name ?? "",
                            excludingProductID: model.editingProductID, onProductSelected: { product, portion in
                    if let ingredient = item.ingredient {
                        model.update(id: ingredient.id, product: product, searchPortion: portion)
                    } else {
                        model.add(product, searchPortion: portion)
                    }
                }, onSaved: {})
                .presentationBackground(ExpCalcStyle.canvas)
            }
        }
        .interactiveDismissDisabled(model.saving)
    }

    private var ingredientsSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(L("Ингредиенты")).expFont(.subheadline)
                Spacer()
                Text(L("%@ г сырья", diaryNumber(model.rawWeight))).expFont(.caption)
            }
            .foregroundStyle(.secondary)
            ForEach($model.ingredients) { $ingredient in
                MealProductCard(product: ingredient.product, grams: ingredient.weight,
                                error: ingredient.nutrition == nil ? L("КБЖУ недоступны. Замени ингредиент.") : nil,
                                inlinePortion: QuickPortionField(product: ingredient.product, api: api, draft: $ingredient.portion),
                                edit: { selection = Selection(ingredient: ingredient, editing: true) },
                                search: { selection = Selection(ingredient: ingredient) },
                                remove: { model.remove(id: ingredient.id) })
            }
            Button { selection = Selection() } label: {
                Label(model.ingredients.isEmpty ? L("Найти продукт") : L("Добавить ингредиент"), fixedSymbol: "plus")
                    .frame(maxWidth: .infinity, minHeight: 35)
            }
            .buttonStyle(.glass)
            .tint(.primary)
            .disabled(!model.canAddIngredient)
        }
    }

    private var weightSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("Вес готового блюда")).expFont(.subheadline).foregroundStyle(.secondary)
                Spacer()
                if !model.finishedWeight.isEmpty {
                    Button(L("Взять сумму ингредиентов")) { model.finishedWeight = "" }
                        .expFont(.caption)
                        .buttonStyle(.borderless)
                        .tint(.primary)
                }
            }
            HStack {
                TextField(model.rawWeight > 0 ? diaryNumber(model.rawWeight) : "0", text: $model.finishedWeight)
                    .keyboardType(.decimalPad)
                    .accessibilityLabel(L("Вес готового блюда"))
                Text(L("г")).foregroundStyle(.secondary)
            }
            .expInputSurface()
            Text(L("После готовки вес может измениться из-за воды. Взвесь готовое блюдо для точного расчёта на 100 г."))
                .expFont(.caption).foregroundStyle(.secondary)
        }
    }

    private func nutritionSummary(_ totals: RecipeNutrition, per100g: RecipeNutrition) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 10) {
                nutritionBlock(L("Всё блюдо"), values: totals)
                nutritionBlock(L("На 100 г"), values: per100g)
            }
            VStack(spacing: 10) {
                nutritionBlock(L("Всё блюдо"), values: totals)
                nutritionBlock(L("На 100 г"), values: per100g)
            }
        }
    }

    private func nutritionBlock(_ title: String, values: RecipeNutrition) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).expFont(.caption, weight: .semibold).foregroundStyle(.secondary)
            Text(L("%@ ккал", diaryNumber(values.calories, digits: 0...0)))
                .expFont(.title3, weight: .semibold).monospacedDigit()
            Text(L("Б %@ · Ж %@ · У %@", diaryNumber(values.protein, digits: 1...1), diaryNumber(values.fat, digits: 1...1), diaryNumber(values.carbs, digits: 1...1)))
                .expFont(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .mealCard()
    }

    private func save() async {
        if let recipe = await model.save() { onSaved(recipe) }
    }
}
