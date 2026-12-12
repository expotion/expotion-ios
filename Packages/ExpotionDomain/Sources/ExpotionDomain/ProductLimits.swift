import Foundation

public enum ProductLimits {
    public static let maxNameLength = 53
    public static let maxBrandLength = 32
    public static let maxCalories = 900
    public static let maxMacro = 100

    public static func name(_ value: String) -> String {
        limitedText(value, maximumLength: maxNameLength)
    }

    public static func brand(_ value: String?) -> String? {
        guard let value else { return nil }
        let result = limitedText(value, maximumLength: maxBrandLength)
        return result.isEmpty ? nil : result
    }

    public static func calories(_ value: Double?) -> Double? { bounded(value, maximum: maxCalories) }

    public static func macro(_ value: Double?) -> Double? { bounded(value, maximum: maxMacro) }

    public static func validNutrition(calories: Double?, protein: Double?, fat: Double?, carbs: Double?) -> Bool {
        Self.calories(calories) != nil && [protein, fat, carbs].allSatisfy { macro($0) != nil }
    }

    public static func limitInput(_ input: String, maximumLength: Int) -> String {
        input.count <= maximumLength ? input : limitedText(input, maximumLength: maximumLength)
    }

    private static func limitedText(_ input: String, maximumLength: Int) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(maximumLength)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func bounded(_ value: Double?, maximum: Int) -> Double? {
        guard let value, value.isFinite, (0...Double(maximum)).contains(value) else { return nil }
        return value
    }
}
