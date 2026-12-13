import ExpotionDesign
import SwiftUI

struct MealProductPicker: View {
    private var creation: PortionDiary?
    @State private var creating = false
    private let onSelected: (Product) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var model: MealProductPickerModel

    init(api: APIClient, creation: PortionDiary? = nil, initialQuery: String = "", initialProducts: [Product] = [], onSelected: @escaping (Product) -> Void) {
        self.init(products: api.productRepository, initialQuery: initialQuery, initialProducts: initialProducts, onSelected: onSelected)
        self.creation = creation
    }

    init(products: any MealProductLookup, initialQuery: String = "", initialProducts: [Product] = [], onSelected: @escaping (Product) -> Void) {
        self.onSelected = onSelected
        _model = State(initialValue: MealProductPickerModel(
            products: products, initialQuery: initialQuery, initialProducts: initialProducts
        ))
    }

    var body: some View {
        MealPopup(title: "Выбор продукта", subtitle: "Название или бренд", close: { if !model.resolving { dismiss() } }) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 9) {
                    ExpSymbol("magnifyingglass").foregroundStyle(.secondary)
                    TextField("Поиск продукта", text: $model.query)
                        .submitLabel(.search)
                        .accessibilityIdentifier("meal.product.lookup")
                }
                .expInputSurface()

                if creation != nil {
                    Button { creating = true } label: {
                        Label("Создать продукт", fixedSymbol: "plus")
                    }
                    .buttonStyle(.glass)
                    .disabled(model.resolving)
                }
                if let error = model.error {
                    Label(error, fixedSymbol: "exclamationmark.circle").foregroundStyle(.red)
                }
                if (model.searching && model.visibleResults.isEmpty) || model.resolving {
                    ProgressView(model.searching ? "Ищем…" : "Открываем…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 22)
                } else if !model.visibleResults.isEmpty {
                    ForEach(model.visibleResults) { product in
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
                } else if model.error == nil {
                    Text(model.hasQuery ? "Продукт не найден." : "Введи название продукта.")
                        .expFont(.subheadline).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 22)
                }
            }
        }
        .sheet(isPresented: $creating) {
            if let creation {
                ProductEditorView(api: creation.api, day: creation.day, name: model.query, onExistingSelected: created, onSaved: created)
                    .presentationBackground(ExpCalcStyle.canvas)
            }
        }
        .presentationBackground(ExpCalcStyle.canvas)
        .presentationCornerRadius(28)
        .task(id: model.query) { await model.search() }
        .interactiveDismissDisabled(model.resolving)
    }

    private func created(_ product: Product) {
        creating = false
        onSelected(product)
        dismiss()
    }

    private func select(_ product: Product) async {
        guard let selected = await model.select(product) else { return }
        onSelected(selected)
        dismiss()
    }
}
