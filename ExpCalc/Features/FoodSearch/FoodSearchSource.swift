import Foundation

/// A snapshot before the network refresh. Pending edits take priority over cached entries.
struct FoodSearchSnapshot: Sendable {
    let saved: [Product]
    let pending: [Product]

    var history: [Product] {
        var seen = Set<String>()
        return (pending.reversed() + saved).filter { seen.insert($0.id).inserted }
    }
}

protocol FoodHistoryReading: Sendable {
    func cachedHistory() async -> [Product]
    func diaryEntries(through today: String) async -> [Entry]
    func refreshedHistory(through today: String) async throws -> [Product]?
}

protocol FoodCatalogSearching: Sendable {
    var cacheOwner: String? { get }
    func snapshot(for query: String) async -> FoodSearchSnapshot
    func isOffline() async -> Bool
    func fetch(_ query: String) async throws -> [Product]
    func fetchMine(_ query: String) async throws -> [Product]
}

struct DiaryProductSource: FoodHistoryReading, FoodCatalogSearching {
    let api: APIClient
    let recognizesBarcodes: Bool

    var cacheOwner: String? { api.userID.map { "\(api.cacheEnvironment):\($0)" } }

    func snapshot(for query: String) async -> FoodSearchSnapshot {
        let saved = await LocalCatalog.shared.search(query, api: api)
        let pending = await OfflineStore.shared.products(api: api)
        return FoodSearchSnapshot(saved: saved, pending: pending)
    }

    func isOffline() async -> Bool {
        await OfflineStore.shared.isOffline(api: api)
    }

    func cachedHistory() async -> [Product] {
        await snapshot(for: "").history
    }

    func diaryEntries(through today: String) async -> [Entry] {
        await api.diary.recentEntries(from: CatalogCachePolicy.beginningOfHistory, through: today)
    }

    func refreshedHistory(through today: String) async throws -> [Product]? {
        let cache = LocalCatalog.shared
        // Inclusive cursor keeps same-day meals up to date without reloading years of data.
        let start = await cache.historyStart(api: api, through: today)
        guard !Task.isCancelled, !(await isOffline()) else { return nil }
        let rows = try await api.diaryRepository.entries(from: start, to: today)
        try Task.checkCancellation()
        await cache.storeEntries(rows, api: api, syncedThrough: today)
        return await cachedHistory()
    }

    func resolveBarcode(_ barcode: String) async throws -> Product? {
        try await api.productRepository.resolveBarcode(barcode)
    }

    func fetchMine(_ query: String) async throws -> [Product] {
        try await api.productRepository.myProducts(query: query)
    }

    func fetch(_ query: String) async throws -> [Product] {
        if recognizesBarcodes, let code = BarcodeQuery.exactCode(query) {
            return try await BarcodeQuery.lookup(code, api: api).map { [$0] } ?? []
        }
        return try await api.productRepository.searchProducts(query: query)
    }
}
