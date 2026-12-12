import Foundation
import Observation

@MainActor
@Observable
final class FoodSearchModel {
    var query = ""
    var retry = 0
    private var recentEntries: [Entry]
    private var history: [Product] = []
    private var recentLoading = true
    private var catalog: [Product] = []
    private var catalogQuery: String?
    private var catalogRefreshing = false

    private let cache: ProductSearchCache
    private let debounce: Duration

    init(entries: [Entry] = [], cache: ProductSearchCache = .shared,
         debounce: Duration = FoodSearchPolicy.debounce) {
        recentEntries = entries
        self.cache = cache
        self.debounce = debounce
    }

    var term: String { query.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    var isLoading: Bool {
        term.isEmpty ? recentLoading : catalogRefreshing || catalogQuery != term
    }

    func results(hiding isHidden: (String) -> Bool) -> [Product] {
        var seen = Set<String>()
        let recent = recentEntries.compactMap { entry -> Product? in
            guard !isHidden(entry.id), seen.insert(entry.product.id).inserted else { return nil }
            return entry.product
        }
        guard !term.isEmpty else {
            if recent.isEmpty { return history }
            return recent + history.filter { !seen.contains($0.id) }
        }
        let matchingCatalog = catalogQuery == term ? catalog : []
        if BarcodeQuery.exactCode(term) != nil { return matchingCatalog }
        let catalogByID = Dictionary(matchingCatalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return mergeProductSearch(recent: recent, catalog: matchingCatalog, query: term).map { product in
            guard let match = catalogByID[product.id], match.serving != nil || match.servings != nil else { return product }
            var enriched = product
            enriched.serving = match.serving ?? product.serving
            enriched.servings = match.servings ?? product.servings
            return enriched
        }
    }

    func loadRecent(from source: any FoodHistoryReading, today: String = DiaryDay.key(.now)) async {
        defer { if !Task.isCancelled { recentLoading = false } }
        let local = await source.cachedHistory()
        guard !Task.isCancelled else { return }
        history = local
        if local.isEmpty {
            let recent = await source.diaryEntries(through: today)
            guard !Task.isCancelled else { return }
            recentEntries = recent
        }
        // ConnectionPresenter owns network errors. Keep the existing index visible.
        guard let refreshed = try? await source.refreshedHistory(through: today),
              !Task.isCancelled else { return }
        recentEntries = []
        history = refreshed
    }

    func search(_ query: String, in source: any FoodCatalogSearching) async {
        guard !Task.isCancelled, query == term else { return }
        let owner = source.cacheOwner
        let preview = cache.preview(query, userID: owner)
        catalog = preview
        catalogQuery = query
        catalogRefreshing = !query.isEmpty
        guard !query.isEmpty else { return }

        let code = BarcodeQuery.exactCode(query)
        let local = await source.snapshot(for: query)
        guard !Task.isCancelled, query == term else { return }
        if let code {
            catalog = local.pending.first { $0.barcode == code }.map { [$0] } ?? local.saved
        } else {
            catalog = mergeProductSearch(recent: local.pending + local.saved, catalog: preview, query: query)
        }
        defer {
            if !Task.isCancelled, query == term { catalogRefreshing = false }
        }
        guard !(await source.isOffline()) else { return }
        do {
            try await Task.sleep(for: debounce)
            guard query == term else { return }
            let products = try await source.fetch(query)
            guard !Task.isCancelled, query == term else { return }
            if code == nil {
                cache.store(products, query: query, userID: owner)
                catalog = mergeProductSearch(recent: local.pending, catalog: products + local.saved, query: query)
            } else {
                catalog = products
            }
        } catch {
            // A failed refresh never clears offline matches or presents a second error.
        }
    }
}
