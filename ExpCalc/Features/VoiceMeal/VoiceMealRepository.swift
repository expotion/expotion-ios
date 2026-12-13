import Foundation

protocol VoiceMealWriting: Sendable {
    func resolve(product: Product) async throws -> Product
    func record(product: Product, grams: Double, day: String, meal: MealType, sampleID: UUID?) async throws -> String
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
        let phrase = VoiceProductMatcher.lookup(query)
        guard phrase.count >= VoiceProductMatcher.minimumQueryLength else { return [] }
        let cached = await LocalCatalog.shared.search(phrase, api: products.context)
        let local = VoiceProductMatcher.ranked(cached, query: query)
        if let first = local.first, VoiceProductMatcher.lookup(first.name) == phrase { return local }
        try Task.checkCancellation()
        do {
            let remote = try await products.searchProducts(query: phrase, limit: VoiceProductMatcher.candidateLimit)
            return VoiceProductMatcher.ranked(remote + local, query: query)
        } catch {
            guard !Task.isCancelled, !local.isEmpty else { throw error }
            return local
        }
    }

    func servingDetails(id: String) async throws -> Product {
        try await products.productServingDetails(id: id)
    }

    func resolve(product: Product) async throws -> Product {
        try await materializeMealProduct(product, products: products)
    }

    func record(product: Product, grams: Double, day: String, meal: MealType, sampleID: UUID?) async throws -> String {
        try await diary.addEntry(productID: product.id, grams: grams, date: day, meal: meal, voiceSampleID: sampleID).id
    }

    func confirm(sampleID: UUID, entryIDs: [String]) async {
        await VoiceMealRemote(http: diary.context.http).confirm(sampleID: sampleID, entryIDs: entryIDs)
    }
}
