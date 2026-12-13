import Foundation

extension Product {
    func diaryNutrient(_ field: KeyPath<Product, Double?>, grams: Double) -> Double? {
        let raw = self[keyPath: field]
        let nutrient = field == \Product.caloriesPer100g ? ProductLimits.calories(raw) : ProductLimits.macro(raw)
        guard let nutrient, grams.isFinite, grams > 0 else { return nil }
        let portion = nutrient * (grams / 100)
        return portion.isFinite ? portion : nil
    }

    var hasInvalidDiaryNutrition: Bool {
        if let calories = caloriesPer100g, ProductLimits.calories(calories) == nil { return true }
        return [proteinPer100g, fatPer100g, carbsPer100g].compactMap { $0 }
            .contains { ProductLimits.macro($0) == nil }
    }
}
