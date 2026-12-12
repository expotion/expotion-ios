import SwiftUI

struct RecipeEditorView: View {
    let api: APIClient
    let onCreated: (Product) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var ingredients: [Ingredient] = []
    @State private var finishedWeight = ""
    @State private var choosingProduct = false
    @State private var saving = false
    @State private var error: String?

    private struct Ingredient: Identifiable {
        let id = UUID()
        let product: Product
        var grams = ""

        var weight: Double? { recipeWeight(grams) }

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

    private var rawWeight: Double { ingredients.compactMap(\.weight).reduce(0, +) }

    private var cookedWeight: Double? {
        finishedWeight.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? recipeWeight(String(rawWeight)) : recipeWeight(finishedWeight)
    }

    private var canSave: Bool {
        ProductLimits.name(name).count >= 2
            && !ingredients.isEmpty && ingredients.allSatisfy { $0.weight != nil && $0.nutrition != nil }
            && nutritionPer100g?.isValidPer100g == true && !saving
    }

    private var totals: RecipeNutrition? {
        let nutrition = ingredients.compactMap(\.nutrition)
        guard !nutrition.isEmpty, nutrition.count == ingredients.count else { return nil }
        return nutrition.reduce(RecipeNutrition(), +)
    }

    private var nutritionPer100g: RecipeNutrition? {
        guard let cookedWeight, let totals else { return nil }
        return totals.scaled(by: 100 / cookedWeight)
    }

    var body: some View {
        MealPopup(title: "Новое блюдо", subtitle: "Состав, вес и КБЖУ", close: { if !saving { dismiss() } }) {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Название блюда").expFont(.subheadline).foregroundStyle(.secondary)
                    TextField("Рагу из лосося", text: Binding(
                        get: { name },
                        set: { name = ProductLimits.limitInput($0, maximumLength: ProductLimits.maxNameLength) }
                    )).expInputSurface()
                }
                ingredientsSection
                weightSection
                if let per100g = nutritionPer100g, let totals {
                    if per100g.isValidPer100g {
                        nutritionSummary(totals, per100g: per100g)
                    } else {
                        Text("Проверь вес готового блюда. \(APIError.invalidProductNutrition.localizedDescription)")
                            .expFont(.footnote).foregroundStyle(.red)
                    }
                }
                if let error { Label(error, fixedSymbol: "exclamationmark.circle").foregroundStyle(.red) }
                ExpPrimaryButton(title: saving ? "Сохраняем…" : "Создать блюдо") {
                    Task { await save() }
                }
                .disabled(!canSave)
            }
            .disabled(saving)
            .submitLabel(.return)
            .onSubmit { Task { await save() } }
        }
        .sheet(isPresented: $choosingProduct) {
            MealProductPicker(api: api) { product in
                ingredients.append(Ingredient(product: product))
            }
        }
        .interactiveDismissDisabled(saving)
    }

    private var ingredientsSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Ингредиенты").expFont(.subheadline)
                Spacer()
                Text("\(rawWeight.formatted(.number.precision(.fractionLength(0...1)))) г сырья").expFont(.caption)
            }
            .foregroundStyle(.secondary)
            ForEach($ingredients) { $ingredient in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(ProductLimits.name(ingredient.product.name)).expFont(.subheadline, weight: .semibold)
                        Spacer()
                        Button("Удалить", role: .destructive) {
                            let id = ingredient.id
                            ingredients.removeAll { $0.id == id }
                        }
                        .expFont(.caption)
                        .buttonStyle(.borderless)
                    }
                    HStack {
                        TextField("Вес", text: $ingredient.grams)
                            .keyboardType(.decimalPad)
                            .accessibilityLabel("Вес продукта \(ingredient.product.name)")
                        Text("г").foregroundStyle(.secondary)
                    }
                    .expInputSurface()
                    if ingredient.nutrition == nil {
                        Text("КБЖУ недоступны. Замени ингредиент.")
                            .expFont(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .mealCard()
            }
            Button { choosingProduct = true } label: {
                Label(ingredients.isEmpty ? "Найти продукт" : "Добавить ингредиент", fixedSymbol: "plus")
                    .frame(maxWidth: .infinity, minHeight: 35)
            }
            .buttonStyle(.glass)
            .tint(.primary)
            .disabled(ingredients.count >= 50)
        }
    }

    private var weightSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Вес готового блюда").expFont(.subheadline).foregroundStyle(.secondary)
                Spacer()
                if !finishedWeight.isEmpty {
                    Button("Взять сумму ингредиентов") { finishedWeight = "" }
                        .expFont(.caption)
                        .buttonStyle(.borderless)
                        .tint(.primary)
                }
            }
            HStack {
                TextField(rawWeight > 0 ? rawWeight.formatted(.number.precision(.fractionLength(0...1))) : "0", text: $finishedWeight)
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
        guard canSave, let cookedWeight else { return }
        saving = true
        defer { saving = false }
        error = nil
        do {
            let selected = ingredients.compactMap { ingredient in
                ingredient.weight.map { RecipeDraft.Ingredient(productId: ingredient.product.id, grams: $0) }
            }
            let recipe = try await api.createRecipe(RecipeDraft(
                name: ProductLimits.name(name),
                ingredients: selected,
                finishedWeight: cookedWeight
            ))
            onCreated(recipe.product)
        } catch {
            self.error = ConnectionRegion.inlineMessage(for: error)
        }
    }
}

private struct RecipeNutrition {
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
    guard let grams = Double(input.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")),
          grams.isFinite, grams > 0, grams <= 100_000 else { return nil }
    return grams
}

struct MealProductPicker: View {
    let api: APIClient
    let onSelected: (Product) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [Product] = []
    @State private var resultQuery = ""
    @State private var searching = false
    @State private var resolving = false
    @State private var error: String?

    init(api: APIClient, initialQuery: String = "", initialProducts: [Product] = [], onSelected: @escaping (Product) -> Void) {
        self.api = api
        self.onSelected = onSelected
        _query = State(initialValue: initialQuery)
        _results = State(initialValue: initialProducts)
        _resultQuery = State(initialValue: initialQuery.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var visibleResults: [Product] {
        resultQuery == query.trimmingCharacters(in: .whitespacesAndNewlines) ? results : []
    }

    var body: some View {
        MealPopup(title: "Выбор продукта", subtitle: "Название или бренд", close: { if !resolving { dismiss() } }) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 9) {
                    ExpSymbol("magnifyingglass").foregroundStyle(.secondary)
                    TextField("Поиск продукта", text: $query)
                        .submitLabel(.search)
                }
                .expInputSurface()

                if let error {
                    Label(error, fixedSymbol: "exclamationmark.circle").foregroundStyle(.red)
                }
                if (searching && visibleResults.isEmpty) || resolving {
                    ProgressView(searching ? "Ищем…" : "Открываем…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 22)
                } else if !visibleResults.isEmpty {
                    ForEach(visibleResults) { product in
                        Button { Task { await select(product) } } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(ProductLimits.name(product.name)).foregroundStyle(.primary)
                                if let brand = ProductLimits.brand(product.brand) {
                                    Text(brand).expFont(.caption).foregroundStyle(.secondary)
                                }
                                if let calories = ProductLimits.calories(product.caloriesPer100g) {
                                    Text("\(calories.formatted(.number.precision(.fractionLength(0...1)))) ккал на 100 г")
                                        .expFont(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .mealCard()
                        }
                        .buttonStyle(.plain)
                    }
                } else if error == nil {
                    Text(query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 ? "Продукт не найден." : "Введи название продукта.")
                        .expFont(.subheadline).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 22)
                }
            }
        }
        .presentationBackground(ExpCalcStyle.canvas)
        .presentationCornerRadius(28)
        .task(id: query) { await search(query) }
        .interactiveDismissDisabled(resolving)
    }

    private func search(_ value: String) async {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.count >= 2 else {
            results = []
            searching = false
            error = nil
            return
        }
        searching = true
        error = nil
        do {
            try await Task.sleep(for: .milliseconds(230))
            let products = try await api.searchProducts(query: normalized, limit: 12)
            try Task.checkCancellation()
            results = products
            resultQuery = normalized
            searching = false
        } catch {
            guard !Task.isCancelled else { return }
            searching = false
            guard !ConnectionRegion.needsCheck(error) else { return }
            results = []
            self.error = ConnectionRegion.inlineMessage(for: error)
        }
    }

    private func select(_ product: Product) async {
        guard !resolving else { return }
        resolving = true
        error = nil
        defer { resolving = false }
        do {
            onSelected(try await materializeMealProduct(product, api: api))
            dismiss()
        } catch {
            self.error = ConnectionRegion.inlineMessage(for: error)
        }
    }
}

func materializeMealProduct(_ product: Product, api: APIClient) async throws -> Product {
    guard product.id.hasPrefix("catalog:") || product.catalog == true else { return product }
    guard let barcode = product.barcode, let resolved = try await api.resolveBarcode(barcode) else {
        throw MealEntryError.missingProduct
    }
    return resolved
}

enum MealEntryError: LocalizedError {
    case missingProduct
    case emptyRecording

    var errorDescription: String? {
        switch self {
        case .missingProduct: "Не удалось открыть продукт из каталога."
        case .emptyRecording: "В записи не нашлось продуктов. Назови, что съел и сколько."
        }
    }
}

struct MealPopup<Content: View>: View {
    let title: String
    let subtitle: String
    let close: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).expFont(.title2, weight: .semibold)
                        .accessibilityAddTraits(.isHeader)
                    Text(subtitle).expFont(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                ExpIconButton(title: "Закрыть", icon: "xmark", size: 44, action: close)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 17)
            Divider()
            ScrollView {
                content.padding(24).frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }
}

extension View {
    func mealCard() -> some View {
        expCard(padding: 12, radius: 13)
    }
}
