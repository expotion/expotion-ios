import Foundation

struct ProductEstimate: Decodable, Sendable {
    let name: String
    let brand: String?
    let caloriesPer100g: Double
    let proteinPer100g: Double
    let fatPer100g: Double
    let carbsPer100g: Double
    let confidence: String?
    let notes: String?
}
