import ExpotionDesign
import SwiftUI

struct RecipeEditorView: View {
    private let api: APIClient
    private let day: String
    private let onCreated: (Product) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var model: RecipeEditorModel
    @State private var selection: Selection?

    private struct Selection: Identifiable {
        let id = UUID()
        var ingredient: RecipeEditorModel.Ingredient?
        var editing = false
    }

    init(api: APIClient, day: String, initialName: String = "", onCreated: @escaping (Product) -> Void) {
        self.api = api
        self.day = day
        let editor = RecipeEditorModel(recipes: api.recipeRepository)
        editor.setName(initialName)
        _model = State(initialValue: editor)
        self.onCreated = onCreated
    }

    var body: some View {
        MealPopup(title: "Новое блюдо", subtitle: "Состав, вес и КБЖУ", close: { if !model.saving { dismiss() } }) {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Название блюда").expFont(.subheadline).foregroundStyle(.secondary)
                    TextField("Рагу из лосося", text: Binding(
                        get: { model.name },
                        set: model.setName
                    )).expInputSurface()
                }
                ingredientsSection
                weightSection
                if let per100g = model.nutritionPer100g, let totals = model.totals {
                    if per100g.isValidPer100g {
                        nutritionSummary(totals, per100g: per100g)
                    } else {
                        Text("Проверь вес готового блюда. \(APIError.invalidProductNutrition.localizedDescription)")
                            .expFont(.footnote).foregroundStyle(.red)
                    }
                }
                if let error = model.error { Label(error, fixedSymbol: "exclamationmark.circle").foregroundStyle(.red) }
                ExpPrimaryButton(title: model.saving ? "Сохраняем…" : "Создать блюдо") {
                    Task { await save() }
                }
                .disabled(!model.canSave)
            }
            .disabled(model.saving)
            .submitLabel(.return)
            .onSubmit { Task { await save() } }
        }
        .sheet(item: $selection) { item in
            if item.editing, let ingredient = item.ingredient {
                FoodAmountForm(product: ingredient.product, title: "Порция", buttonTitle: "Готово",
                               initialGrams: ingredient.weight, showsMealPicker: false,
                               diary: PortionDiary(api: api, day: day), onClose: { selection = nil }) { product, grams, _ in
                    model.update(id: ingredient.id, product: product, grams: grams)
                    selection = nil
                }
                .presentationBackground(ExpCalcStyle.canvas)
            } else {
                AddFoodView(api: api, day: day, productSearch: .ingredient,
                            initialQuery: item.ingredient?.product.name ?? "", onProductSelected: { product in
                    if let ingredient = item.ingredient {
                        model.update(id: ingredient.id, product: product)
                    } else {
                        model.add(product)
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
                Text("Ингредиенты").expFont(.subheadline)
                Spacer()
                Text("\(model.rawWeight.formatted(.number.precision(.fractionLength(0...1)))) г сырья").expFont(.caption)
            }
            .foregroundStyle(.secondary)
            ForEach(model.ingredients) { ingredient in
                MealProductCard(product: ingredient.product, grams: ingredient.weight,
                                error: ingredient.nutrition == nil ? "КБЖУ недоступны. Замени ингредиент." : nil,
                                edit: { selection = Selection(ingredient: ingredient, editing: true) },
                                search: { selection = Selection(ingredient: ingredient) },
                                remove: { model.remove(id: ingredient.id) })
            }
            Button { selection = Selection() } label: {
                Label(model.ingredients.isEmpty ? "Найти продукт" : "Добавить ингредиент", fixedSymbol: "plus")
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
                Text("Вес готового блюда").expFont(.subheadline).foregroundStyle(.secondary)
                Spacer()
                if !model.finishedWeight.isEmpty {
                    Button("Взять сумму ингредиентов") { model.finishedWeight = "" }
                        .expFont(.caption)
                        .buttonStyle(.borderless)
                        .tint(.primary)
                }
            }
            HStack {
                TextField(model.rawWeight > 0 ? model.rawWeight.formatted(.number.precision(.fractionLength(0...1))) : "0", text: $model.finishedWeight)
                    .keyboardType(.decimalPad)
                    .accessibilityLabel("Вес готового блюда")
                Text("г").foregroundStyle(.secondary)
            }
            .expInputSurface()
            Text("После готовки вес может измениться из-за воды. Взвесь готовое блюдо для точного расчёта на 100 г.")
                .expFont(.caption).foregroundStyle(.secondary)
        }
    }

    private func nutritionSummary(_ totals: RecipeNutrition, per100g: RecipeNutrition) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 10) {
                nutritionBlock("Всё блюдо", values: totals)
                nutritionBlock("На 100 г", values: per100g)
            }
            VStack(spacing: 10) {
                nutritionBlock("Всё блюдо", values: totals)
                nutritionBlock("На 100 г", values: per100g)
            }
        }
    }

    private func nutritionBlock(_ title: String, values: RecipeNutrition) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).expFont(.caption, weight: .semibold).foregroundStyle(.secondary)
            Text("\(values.calories.formatted(.number.precision(.fractionLength(0)))) ккал")
                .expFont(.title3, weight: .semibold).monospacedDigit()
            let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
            Text("Б \(values.protein.formatted(format)) · Ж \(values.fat.formatted(format)) · У \(values.carbs.formatted(format))")
                .expFont(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .mealCard()
    }

    private func save() async {
        if let product = await model.save() { onCreated(product) }
    }
}
