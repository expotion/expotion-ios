import Foundation
import Observation

@MainActor
@Observable
final class FoodSearchModel {
    var query = "" {
        didSet { input = FoodSearchInput(query) }
    }
    private(set) var input = FoodSearchInput("")
    var onlyMine = false
    var retry = 0
    private var recentEntries: [Entry]
    private var history: [Product] = []
    private var recentLoading = true
    private(set) var historyLoaded = false
    private var catalog: [Product] = []
    private var catalogQuery: String?
    private var catalogRefreshing = false
    private var catalogOnlyMine = false

    private let cache: ProductSearchCache
    private let debounce: Duration

    init(entries: [Entry] = [], cache: ProductSearchCache = .shared,
         debounce: Duration = FoodSearchPolicy.debounce) {
        recentEntries = entries
        self.cache = cache
        self.debounce = debounce
    }

    var term: String { input.term }

    var isLoading: Bool {
        if term.isEmpty && !onlyMine { return recentLoading }
        return catalogRefreshing || catalogQuery != term || catalogOnlyMine != onlyMine
    }

    func replaceProduct(_ product: Product) {
        for index in recentEntries.indices where recentEntries[index].product.id == product.id {
            recentEntries[index].product = product
        }
        history = history.map { $0.id == product.id ? product : $0 }
        catalog = catalog.map { $0.id == product.id ? product : $0 }
        cache.clear()
        retry += 1
    }

    func results(hiding isHidden: (String) -> Bool) -> [Product] {
        let matchingCatalog = catalogQuery == term && catalogOnlyMine == onlyMine ? catalog : []
        if onlyMine { return matchingCatalog }
        var seen = Set<String>()
        let recent = recentEntries.compactMap { entry -> Product? in
            guard entry.product.isSearchableFood, !isHidden(entry.id), seen.insert(entry.product.id).inserted else { return nil }
            return entry.product
        }
        guard !term.isEmpty else {
            if recent.isEmpty { return history }
            return recent + history.filter { !seen.contains($0.id) }
        }
        if BarcodeQuery.exactCode(term) != nil { return matchingCatalog }
        let catalogByID = Dictionary(matchingCatalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return mergeProductSearch(recent: recent, catalog: matchingCatalog, query: term).map { product in
            guard let match = catalogByID[product.id] else { return product }
            var enriched = match
            enriched.serving = match.serving ?? product.serving
            enriched.servings = match.servings ?? product.servings
            return enriched
        }
    }

    func loadRecent(from source: any FoodHistoryReading, today: String = DiaryDay.key(.now)) async {
        defer { if !Task.isCancelled { recentLoading = false } }
        let local = await source.cachedHistory()
        guard !Task.isCancelled else { return }
        history = local.filter(\.isSearchableFood)
        if local.isEmpty {
            let recent = await source.diaryEntries(through: today)
            guard !Task.isCancelled else { return }
            recentEntries = recent
        }
        // ConnectionPresenter owns network errors. Keep the existing index visible.
        guard let refreshed = try? await source.refreshedHistory(through: today),
              !Task.isCancelled else { return }
        recentEntries = []
        historyLoaded = true
        history = refreshed.filter(\.isSearchableFood)
    }

    func search(_ query: String, in source: any FoodCatalogSearching) async {
        guard !Task.isCancelled, query == term else { return }
        catalogOnlyMine = onlyMine
        if onlyMine {
            await searchMine(query, in: source)
            return
        }
        let owner = source.cacheOwner
        let preview = cache.preview(query, userID: owner).filter(\.isSearchableFood)
        catalog = preview
        catalogQuery = query
        catalogRefreshing = !query.isEmpty
        guard !query.isEmpty else { return }

        let code = BarcodeQuery.exactCode(query)
        let local = await source.snapshot(for: query)
        guard !Task.isCancelled, !onlyMine, query == term else { return }
        let pending = local.pending.filter(\.isSearchableFood)
        let saved = local.saved.filter(\.isSearchableFood)
        if let code {
            catalog = pending.first { $0.barcode == code }.map { [$0] } ?? saved
        } else {
            catalog = mergeProductSearch(recent: pending + saved, catalog: preview, query: query)
        }
        defer {
            if !Task.isCancelled, !onlyMine, query == term { catalogRefreshing = false }
        }
        guard !(await source.isOffline()) else { return }
        do {
            try await Task.sleep(for: debounce)
            guard !onlyMine, query == term else { return }
            let products = try await source.fetch(query).filter(\.isSearchableFood)
            guard !Task.isCancelled, !onlyMine, query == term else { return }
            if code == nil {
                cache.store(products, query: query, userID: owner)
                catalog = mergeProductSearch(recent: pending, catalog: products + saved, query: query)
            } else {
                catalog = products
            }
        } catch {
            // A failed refresh never clears offline matches or presents a second error.
        }
    }

    private func searchMine(_ query: String, in source: any FoodCatalogSearching) async {
        catalog = []
        catalogQuery = query
        catalogRefreshing = true
        defer {
            if !Task.isCancelled, onlyMine, query == term { catalogRefreshing = false }
        }
        let local = await source.snapshot(for: query)
        guard !Task.isCancelled, onlyMine, query == term else { return }
        let words = query.lowercased().split(separator: " ")
        let pending = local.pending.filter { product in
            let text = [product.name, product.brand, product.barcode].compactMap { $0 }.joined(separator: " ").lowercased()
            return words.allSatisfy { text.contains($0) }
        }

        // Keep distinct recipes with identical macros. Only the same product ID is a duplicate.
        func combined(with products: [Product]) -> [Product] {
            var ids = Set<String>()
            return (pending + products).filter {
                $0.isMine == true && $0.isSearchableFood && ids.insert($0.id).inserted
            }
        }
        catalog = combined(with: local.saved)
        do {
            if !query.isEmpty { try await Task.sleep(for: debounce) }
            guard !Task.isCancelled, onlyMine, query == term else { return }
            // The repository also reads owned products outside diary history when offline.
            let products = try await source.fetchMine(query)
            guard !Task.isCancelled, onlyMine, query == term else { return }
            catalog = combined(with: products)
        } catch {
            // Keep the local matches. ConnectionPresenter handles network errors.
        }
    }
}

private extension Product {
    var isSearchableFood: Bool { externalSource != "recipe-snapshot" }
}
