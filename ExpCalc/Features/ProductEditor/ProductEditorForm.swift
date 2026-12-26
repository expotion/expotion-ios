import Foundation

enum ProductInputLimits {
    static let numericLength = 24
    static let maximumServingGrams = 100_000.0
    static let servingNameLength = 32
}

/// Independent value state for creating, copying and updating a product.
struct ProductEditorForm {
    let copyOf: String?
    private(set) var editingID: String?
    var name: String
    var barcode: String
    var brand = ""
    var servings: [ServingField] = []
    private(set) var nutrition: [NutritionInput: String] = [:]
    private var overlongNutritionFields: Set<NutritionInput> = []
    private(set) var inferredField: NutritionInput?
    private(set) var estimateNote: String?

    init(copyFrom: Product? = nil, name: String = "", barcode: String = "", label: LabelNutrition = LabelNutrition()) {
        copyOf = copyFrom?.id
        self.name = ProductLimits.name(copyFrom?.name ?? name)
        self.barcode = copyFrom == nil ? barcode : ""
        applyLabel(label)
        if let source = copyFrom { populate(from: source) }
    }

    init(editing product: Product) {
        self.init(name: product.name, barcode: product.barcode ?? "")
        editingID = product.id
        populate(from: product)
    }

    private mutating func populate(from source: Product) {
        brand = ProductLimits.brand(source.brand) ?? ""
        nutrition = [:]
        for field in NutritionInput.allCases {
            if let value = source[keyPath: field.nutrient], value.isFinite {
                nutrition[field] = value.formatted(.number.grouping(.never))
            }
        }
        servings = ServingField.fields(for: source)
    }

    mutating func updateServingName(id: String, text: String) {
        guard let index = servings.firstIndex(where: { $0.id == id }) else { return }
        let visible = text.filter { !$0.isNewline && !$0.unicodeScalars.contains { $0.properties.generalCategory == .control } }
        servings[index].customName = String(visible.prefix(ProductInputLimits.servingNameLength))
    }

    var cleanName: String { ProductLimits.name(name) }
    var cleanBrand: String? { ProductLimits.brand(brand) }

    var draft: ProductDraft? {
        let units = servings.compactMap(\.value)
        guard !cleanName.isEmpty, units.count == servings.count, !hasDuplicateUnit,
              let kcal = nutritionValue(.energy),
              let protein = nutritionValue(.protein),
              let fat = nutritionValue(.fat),
              let carbs = nutritionValue(.carbs)
        else { return nil }

        return ProductDraft(
            name: cleanName, brand: cleanBrand, barcode: nonemptyFoodText(barcode),
            caloriesPer100g: kcal, proteinPer100g: protein, fatPer100g: fat, carbsPer100g: carbs,
            servings: units.isEmpty && copyOf == nil && editingID == nil ? nil : units, copyOf: copyOf
        )
    }

    var hasDuplicateUnit: Bool {
        let titles = servings.map { field in
            field.customName.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? field.title
        }.filter { !$0.isEmpty }.map { $0.lowercased() }
        return Set(titles).count != titles.count
    }

    private static func readValues(_ label: LabelNutrition) -> [NutritionInput: String] {
        let fields: [NutritionInput: Double?] = [
            .energy: label.calories, .protein: label.protein, .fat: label.fat, .carbs: label.carbs
        ]
        return fields.compactMapValues { $0?.formatted(.number.grouping(.never)) }
    }

    mutating func applyLabel(_ label: LabelNutrition) {
        guard label.hasValues else { return }
        let values = Self.readValues(label)
        for (key, value) in values where nutrition[key, default: ""].isEmpty || inferredField == key {
            nutrition[key] = value
            overlongNutritionFields.remove(key)
            if inferredField == key { inferredField = nil }
        }
        estimateNote = L("Считано с упаковки. Проверь значения перед сохранением.")
    }

    var nutritionValidationMessage: String? {
        if let invalid = NutritionInput.allCases.first(where: {
            nonemptyFoodText(nutrition[$0] ?? "") != nil && nutritionValue($0) == nil
        }) {
            return L("%@: укажи число от 0 до %lld.", invalid.title, invalid.maximum)
        }
        if let target = inferredField, let inferred = inferredNutritionValue(target), target.bounded(inferred) == nil {
            return L("Не удалось рассчитать допустимое значение. Проверь остальные поля КБЖУ.")
        }
        return nil
    }

    private func nutritionValue(_ field: NutritionInput) -> Double? {
        guard !overlongNutritionFields.contains(field) else { return nil }
        return field.bounded(foodNumber(nutrition[field] ?? ""))
    }

    private func inferredNutritionValue(_ target: NutritionInput) -> Double? {
        let known = NutritionInput.allCases.filter { $0 != target }
        let values = known.compactMap { field in nutritionValue(field).map { $0 * field.energyFactor } }
        guard values.count == known.count else { return nil }
        return -values.reduce(0, +) / target.energyFactor
    }

    mutating func updateNutrition(_ field: NutritionInput, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let input = String(trimmed.prefix(ProductInputLimits.numericLength))
        nutrition[field] = input
        if trimmed.count > input.count { overlongNutritionFields.insert(field) }
        else { overlongNutritionFields.remove(field) }
        if inferredField == field { inferredField = nil }
        if inferredField == nil {
            let empty = NutritionInput.allCases.filter { nonemptyFoodText(nutrition[$0] ?? "") == nil }
            if empty.count == 1 { inferredField = empty.first }
        }
        guard let target = inferredField else { return }
        guard let value = target.bounded(inferredNutritionValue(target)) else {
            nutrition[target] = ""
            return
        }
        nutrition[target] = value.formatted(.number.grouping(.never).precision(.fractionLength(0...1)))
    }

    mutating func applyEstimate(_ result: ProductEstimate) {
        if let suggestedBrand = ProductLimits.brand(result.brand), cleanBrand == nil { brand = suggestedBrand }
        nutrition = [
            .energy: String(result.caloriesPer100g),
            .protein: String(result.proteinPer100g),
            .fat: String(result.fatPer100g),
            .carbs: String(result.carbsPer100g)
        ]
        overlongNutritionFields.removeAll()
        inferredField = nil
        let confidence = switch result.confidence {
        case "high": L("Высокая уверенность оценки")
        case "medium": L("Средняя уверенность оценки")
        case "low": L("Низкая уверенность оценки")
        default: L("Приблизительные значения")
        }
        estimateNote = [confidence, result.notes ?? L("Проверь значения перед сохранением.")]
            .joined(separator: ". ")
    }
}
