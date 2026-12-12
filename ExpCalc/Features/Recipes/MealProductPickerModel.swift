import Foundation
import Observation

protocol MealProductLookup: Sendable {
    func searchProducts(query: String, limit: Int) async throws -> [Product]
    func resolveBarcode(_ barcode: String) async throws -> Product?
}

extension ProductRepository: MealProductLookup {}

@MainActor @Observable
final class MealProductPickerModel {
    private let products: any MealProductLookup
    private static let minimumQueryLength = 2
    private static let resultLimit = 12
    private static let debounce = Duration.milliseconds(230)

    var query: String
    private var results: [Product]
    private var resultQuery: String
    private(set) var searching = false
    private(set) var resolving = false
    private(set) var error: String?

    init(products: any MealProductLookup, initialQuery: String = "", initialProducts: [Product] = []) {
        self.products = products
        query = initialQuery
        results = initialProducts
        resultQuery = initialQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var normalized: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    var hasQuery: Bool { normalized.count >= Self.minimumQueryLength }
    var visibleResults: [Product] { resultQuery == normalized ? results : [] }

    func search() async {
        let term = normalized
        guard hasQuery else {
            results = []
            searching = false
            error = nil
            return
        }
        searching = true
        error = nil
        do {
            try await Task.sleep(for: Self.debounce)
            let matches = try await products.searchProducts(query: term, limit: Self.resultLimit)
            try Task.checkCancellation()
            results = matches
            resultQuery = term
            searching = false
        } catch {
            guard !Task.isCancelled else { return }
            searching = false
            guard !ConnectionRegion.needsCheck(error) else { return }
            results = []
            self.error = ConnectionRegion.inlineMessage(for: error)
        }
    }

    func select(_ product: Product) async -> Product? {
        guard !resolving else { return nil }
        resolving = true
        error = nil
        defer { resolving = false }
        do {
            return try await materializeMealProduct(product, products: products)
        } catch {
            self.error = ConnectionRegion.inlineMessage(for: error)
            return nil
        }
    }
}
