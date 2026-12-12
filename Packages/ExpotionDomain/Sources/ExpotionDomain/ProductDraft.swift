import Foundation

public struct ProductDraft: Codable, Sendable {
    public var name: String
    public var brand: String? = nil
    public var barcode: String? = nil
    public var caloriesPer100g: Double
    public var proteinPer100g: Double
    public var fatPer100g: Double
    public var carbsPer100g: Double
    public var servings: [ProductServing]? = nil
    public var copyOf: String? = nil

    public init(
        name: String,
        brand: String? = nil,
        barcode: String? = nil,
        caloriesPer100g: Double,
        proteinPer100g: Double,
        fatPer100g: Double,
        carbsPer100g: Double,
        servings: [ProductServing]? = nil,
        copyOf: String? = nil
    ) {
        self.name = name
        self.brand = brand
        self.barcode = barcode
        self.caloriesPer100g = caloriesPer100g
        self.proteinPer100g = proteinPer100g
        self.fatPer100g = fatPer100g
        self.carbsPer100g = carbsPer100g
        self.servings = servings
        self.copyOf = copyOf
    }
}
