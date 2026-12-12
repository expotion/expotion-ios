import Foundation

enum FoodSearchPolicy {
    static let debounce: Duration = .milliseconds(220)
    static let resultLimit = ProductRepository.pageSize
    static let suggestionLifetime: Duration = .seconds(600)
    static let suggestionCount = 12
    static let neighborCount = 3
}

/// In-memory suggestions only. A successful response always replaces the preview.
@MainActor
final class ProductSearchCache {
    static let shared = ProductSearchCache()

    private struct Result {
        let term: String
        let products: [Product]
        let expires: ContinuousClock.Instant
    }

    private var owner: String?
    private var results: [Result] = []

    func clear() {
        owner = nil
        results.removeAll()
    }

    func store(_ products: [Product], query: String, userID: String?, now: ContinuousClock.Instant = .now) {
        guard let userID, !userID.isEmpty, !query.isEmpty, BarcodeQuery.exactCode(query) == nil else { return }
        if owner != userID { clear() }
        owner = userID
        let term = query.lowercased()
        results.removeAll { $0.expires <= now || $0.term == term }
        results.insert(Result(term: term, products: Array(products.prefix(FoodSearchPolicy.resultLimit)), expires: now.advanced(by: FoodSearchPolicy.suggestionLifetime)), at: 0)
        if results.count > FoodSearchPolicy.suggestionCount { results.removeLast() }
    }

    func preview(_ query: String, userID: String?, now: ContinuousClock.Instant = .now) -> [Product] {
        guard let userID, owner == userID, !query.isEmpty, BarcodeQuery.exactCode(query) == nil else { return [] }
        let term = query.lowercased()
        let valid = results.filter { $0.expires > now }
        if let exact = valid.first(where: { $0.term == term }) { return exact.products }
        // Filter nearby searches once per edit, never during scrolling or layout.
        let candidates = valid.filter { $0.term.hasPrefix(term) || term.hasPrefix($0.term) }.prefix(FoodSearchPolicy.neighborCount)
        let matches = mergeProductSearch(recent: candidates.flatMap(\.products), catalog: [], query: term)
        return Array(matches.prefix(FoodSearchPolicy.resultLimit))
    }
}
