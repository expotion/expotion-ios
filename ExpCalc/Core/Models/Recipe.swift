import Foundation

struct Recipe: Codable, Identifiable, Sendable {
    let id: String
    let name: String
    let finishedWeight: Double
    let product: Product
    let ingredients: [Ingredient]

    struct Ingredient: Codable, Identifiable, Sendable {
        let id: String
        let product: Product
        let grams: Double
    }
}

struct RecipeDraft: Codable, Sendable {
    var name: String
    var ingredients: [Ingredient]
    var finishedWeight: Double? = nil

    struct Ingredient: Codable, Sendable {
        let productId: String
        let grams: Double
    }
}
