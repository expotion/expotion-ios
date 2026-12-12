import Foundation

public struct Entry: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let grams: Double
    public let date: String
    public var product: Product
    public var mealType: MealType? = nil
    public var createdAt: String? = nil

    public init(
        id: String,
        grams: Double,
        date: String,
        product: Product,
        mealType: MealType? = nil,
        createdAt: String? = nil
    ) {
        self.id = id
        self.grams = grams
        self.date = date
        self.product = product
        self.mealType = mealType
        self.createdAt = createdAt
    }
}
