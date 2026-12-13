import Foundation

struct ProductRepository: Sendable {
    let context: RepositoryContext
    static let pageSize = CatalogCachePolicy.searchResultLimit
    private static let maximumServingOptions = 15
    private static let maximumServingAmount: Double = 100_000

    func myProducts(query: String) async throws -> [Product] {
        let result: ProductsEnvelope? = try await context.metricRead {
            try await context.http.send("products", query: [
                .init(name: "mine", value: "1"), .init(name: "q", value: query)
            ])
        }
        guard let result else { return await LocalCatalog.shared.mine(query, api: context) }
        let products = await context.diary.resolveServings(result.products.filter { $0.isMine == true })
        await LocalCatalog.shared.store(products, api: context)
        return products
    }

    func searchProducts(query: String, limit: Int = ProductRepository.pageSize) async throws -> [Product] {
        return try await context.localFallback {
            let result: ProductsEnvelope = try await context.http.send("products", query: [
                .init(name: "search", value: query), .init(name: "limit", value: String(limit)),
            ])
            let products = await context.diary.resolveServings(result.products)
            await LocalCatalog.shared.store(products, api: context)
            return products
        } local: {
            await LocalCatalog.shared.search(query, api: context)
        }
    }

    func createProduct(_ draft: ProductDraft) async throws -> Product {
        var normalized = draft
        if draft.copyOf != nil { normalized.barcode = nil }
        if let options = draft.servings {
            guard options.count <= Self.maximumServingOptions, Set(options.map(\.key)).count == options.count,
                  options.allSatisfy({ option in
                      guard let ratio = option.gramsPerUnit else { return false }
                      return !option.key.isEmpty && option.quantity <= Self.maximumServingAmount && option.grams <= Self.maximumServingAmount && ratio <= Self.maximumServingAmount
                  }) else { throw APIError.invalidRequest }
        }
        normalized.name = ProductLimits.name(draft.name)
        normalized.brand = ProductLimits.brand(draft.brand)
        guard !normalized.name.isEmpty else { throw APIError.invalidRequest }
        guard ProductLimits.validNutrition(
            calories: draft.caloriesPer100g, protein: draft.proteinPer100g,
            fat: draft.fatPer100g, carbs: draft.carbsPer100g
        ) else { throw APIError.invalidProductNutrition }
        if !context.replaying, normalized.copyOf?.hasPrefix("offline:") == true { return try await OfflineStore.shared.create(normalized, api: context) }
        return try await context.localFallback {
            let result: ProductEnvelope
            do {
                result = try await context.http.sendJSON("products", method: "POST", body: normalized)
            } catch APIError.failed(status: 400, message: "Проверьте типы, количество и вес порций")
                where normalized.servings?.contains(where: { $0.customName != nil }) == true {
                // Preset-only servers reject custom keys before writing. Keep those units on device.
                var legacy = normalized
                legacy.servings = normalized.servings?.filter { $0.customName == nil }
                result = try await context.http.sendJSON("products", method: "POST", body: legacy)
            }
            guard result.product.id != draft.copyOf else { throw APIError.invalidResponse }
            let product = await context.diary.recordServings(result.product, requested: normalized.servings)
            await LocalCatalog.shared.store([product], api: context)
            return product
        } local: {
            try await OfflineStore.shared.create(normalized, api: context)
        }
    }

    func resolveBarcode(_ barcode: String) async throws -> Product? {
        return try await context.localFallback {
            do {
                let result: ProductEnvelope = try await context.http.sendJSON(
                    "products/barcode", method: "POST", body: ["barcode": barcode]
                )
                let resolved = await context.diary.resolveServings([result.product])
                await LocalCatalog.shared.store(resolved, api: context)
                return resolved.first
            } catch APIError.failed(status: 404, message: _) {
                return nil
            }
        } local: {
            try await OfflineStore.shared.barcode(barcode, api: context)
        }
    }

    func productServingDetails(id: String) async throws -> Product {
        let offline = await OfflineStore.shared.isOffline(api: context)
        if id.hasPrefix("offline") || offline {
            guard let cached = await OfflineStore.shared.product(id: id, api: context) else { throw APIError.invalidRequest }
            return cached
        }
        let result: ProductEnvelope = try await context.http.sendJSON("yazio", method: "POST", body: ["id": id])
        guard result.product.id == id else { throw APIError.invalidResponse }
        return result.product
    }

    func estimateProduct(name: String, brand: String? = nil) async throws -> ProductEstimate {
        let name = ProductLimits.name(name)
        guard name.count >= 2 else { throw APIError.invalidRequest }
        let result: ProductEstimate = try await context.http.sendJSON(
            "ai-product", method: "POST", body: ["name": name, "brand": ProductLimits.brand(brand) ?? ""]
        )
        guard ProductLimits.validNutrition(
            calories: result.caloriesPer100g, protein: result.proteinPer100g,
            fat: result.fatPer100g, carbs: result.carbsPer100g
        ) else { throw APIError.invalidProductNutrition }
        return result
    }
}

private struct ProductsEnvelope: Decodable { let products: [Product] }
private struct ProductEnvelope: Decodable { let product: Product }
