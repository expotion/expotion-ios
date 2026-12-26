import SwiftUI

enum NutritionInput: String, CaseIterable, Identifiable {
    case energy, protein, fat, carbs
    var id: Self { self }

    var title: String {
        switch self {
        case .energy: L("Калории")
        case .protein: L("Белки, г")
        case .fat: L("Жиры, г")
        case .carbs: L("Углеводы, г")
        }
    }

    var energyFactor: Double {
        switch self {
        case .energy: -1
        case .protein, .carbs: 4
        case .fat: 9
        }
    }

    var maximum: Int { self == .energy ? ProductLimits.maxCalories : ProductLimits.maxMacro }

    func bounded(_ value: Double?) -> Double? {
        self == .energy ? ProductLimits.calories(value) : ProductLimits.macro(value)
    }

    var abbreviation: String {
        switch self {
        case .energy: L("К")
        case .protein: L("Б")
        case .fat: L("Ж")
        case .carbs: L("У")
        }
    }

    var color: Color {
        switch self {
        case .energy: .primary
        case .protein: .green
        case .fat: .orange
        case .carbs: .purple
        }
    }

    var nutrient: KeyPath<Product, Double?> {
        switch self {
        case .energy: \.caloriesPer100g
        case .protein: \.proteinPer100g
        case .fat: \.fatPer100g
        case .carbs: \.carbsPer100g
        }
    }

    var goal: KeyPath<Goals, Double> {
        switch self {
        case .energy: \.cal
        case .protein: \.prot
        case .fat: \.fat
        case .carbs: \.carb
        }
    }
}
