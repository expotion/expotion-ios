import Foundation

protocol VoiceMealWriting: Sendable {
    func resolve(product: Product?, query: String) async throws -> Product
    func record(product: Product, grams: Double, day: String, meal: MealType) async throws
}

struct VoiceMealRepository: VoiceCatalogReading, VoiceMealWriting {
    let api: APIClient

    func candidates(for query: String) async throws -> [Product] {
        try await api.searchProducts(query: query, limit: VoiceProductMatcher.candidateLimit)
    }

    func servingDetails(id: String) async throws -> Product {
        try await api.productServingDetails(id: id)
    }

    func resolve(product: Product?, query: String) async throws -> Product {
        if let product { return try await materializeMealProduct(product, api: api) }
        let estimate = try await api.estimateProduct(name: query, brand: nil)
        return try await api.createProduct(ProductDraft(
            name: estimate.name, brand: estimate.brand, barcode: nil,
            caloriesPer100g: estimate.caloriesPer100g, proteinPer100g: estimate.proteinPer100g,
            fatPer100g: estimate.fatPer100g, carbsPer100g: estimate.carbsPer100g
        ))
    }

    func record(product: Product, grams: Double, day: String, meal: MealType) async throws {
        _ = try await api.diaryRepository.addEntry(productID: product.id, grams: grams, date: day, meal: meal)
    }
}
