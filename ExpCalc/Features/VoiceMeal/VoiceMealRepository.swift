import Foundation

protocol VoiceMealWriting: Sendable {
    func resolve(product: Product?, query: String) async throws -> Product
    func record(product: Product, grams: Double, day: String, meal: MealType) async throws -> String
    func confirm(sampleID: UUID, entryIDs: [String]) async
}

struct VoiceMealRepository: VoiceCatalogReading, VoiceMealWriting {
    let products: ProductRepository
    let diary: DiaryRepository

    init(api: APIClient) {
        products = api.productRepository
        diary = api.diaryRepository
    }

    func candidates(for query: String) async throws -> [Product] {
        try await products.searchProducts(query: query, limit: VoiceProductMatcher.candidateLimit)
    }

    func servingDetails(id: String) async throws -> Product {
        try await products.productServingDetails(id: id)
    }

    func resolve(product: Product?, query: String) async throws -> Product {
        if let product { return try await materializeMealProduct(product, products: products) }
        let estimate = try await products.estimateProduct(name: query, brand: nil)
        return try await products.createProduct(ProductDraft(
            name: estimate.name, brand: estimate.brand, barcode: nil,
            caloriesPer100g: estimate.caloriesPer100g, proteinPer100g: estimate.proteinPer100g,
            fatPer100g: estimate.fatPer100g, carbsPer100g: estimate.carbsPer100g
        ))
    }

    func record(product: Product, grams: Double, day: String, meal: MealType) async throws -> String {
        try await diary.addEntry(productID: product.id, grams: grams, date: day, meal: meal).id
    }

    func confirm(sampleID: UUID, entryIDs: [String]) async {
        await VoiceMealRemote(http: diary.context.http).confirm(sampleID: sampleID, entryIDs: entryIDs)
    }
}
