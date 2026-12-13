import Foundation

public struct Product: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public var isMine: Bool?
    public var recipeId: String?
    public var name: String
    public var brand: String? = nil
    public var barcode: String? = nil
    public var caloriesPer100g: Double? = nil
    public var proteinPer100g: Double? = nil
    public var fatPer100g: Double? = nil
    public var carbsPer100g: Double? = nil
    public var catalog: Bool? = nil
    public var externalSource: String? = nil
    public var serving: ProductServing? = nil
    public var servings: [ProductServing]? = nil

    public init(
        id: String,
        name: String,
        brand: String? = nil,
        barcode: String? = nil,
        caloriesPer100g: Double? = nil,
        proteinPer100g: Double? = nil,
        fatPer100g: Double? = nil,
        carbsPer100g: Double? = nil,
        catalog: Bool? = nil,
        externalSource: String? = nil,
        serving: ProductServing? = nil,
        servings: [ProductServing]? = nil,
        isMine: Bool? = nil,
        recipeId: String? = nil
    ) {
        self.id = id
        self.isMine = isMine
        self.recipeId = recipeId
        self.name = name
        self.brand = brand
        self.barcode = barcode
        self.caloriesPer100g = caloriesPer100g
        self.proteinPer100g = proteinPer100g
        self.fatPer100g = fatPer100g
        self.carbsPer100g = carbsPer100g
        self.catalog = catalog
        self.externalSource = externalSource
        self.serving = serving
        self.servings = servings
    }
}
