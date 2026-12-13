import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct FoodSearchModelTests {
    private let milk = Product(id: "milk", name: "Молоко", barcode: "00123456")
    private let bread = Product(id: "bread", name: "Хлеб")
    private let model = FoodSearchModel(cache: ProductSearchCache(), debounce: .zero)

    @Test func offlineSearchKeepsPendingProductAheadOfBarcodeInCache() async {
        let pending = Product(id: "offline:milk", name: "Молоко", barcode: "00123456")
        let source = Catalog(saved: [milk], pending: [pending], offline: true)
        model.query = "  00123456  "
        await model.search(model.term, in: source)
        #expect(model.results { _ in false } == [pending])
        #expect(!model.isLoading)
        #expect(await source.requests == [])
    }

    @Test func failedRefreshKeepsMatchesAndNextQueryHidesThem() async {
        let source = Catalog(saved: [milk])
        model.query = "Молоко"
        await model.search(model.term, in: source)
        #expect(await source.requests == ["Молоко"])
        #expect(model.results { _ in false } == [milk])
        model.query = "Хлеб"
        #expect(model.results { _ in false }.isEmpty)
        #expect(model.isLoading)
        await model.search("Молоко", in: source)
        #expect(await source.requests == ["Молоко"])
    }

    @Test func recentProductIsEnrichedFromSearchWithoutDuplication() async {
        var detailed = milk
        detailed.serving = ProductServing(key: "glass", quantity: 1, grams: 250)
        let model = FoodSearchModel(entries: [entry(milk)], cache: ProductSearchCache(), debounce: .zero)
        model.query = "Молоко"
        await model.search(model.term, in: Catalog(remote: [detailed]))
        #expect(model.results { _ in false } == [detailed])
    }

    @Test func historyFallsBackToDiaryWithHiddenEntriesExcluded() async {
        await model.loadRecent(from: History(entries: [entry(milk), entry(bread)]))
        #expect(model.results { $0 == milk.id } == [bread])
        #expect(!model.isLoading)
        await model.loadRecent(from: History(entries: [], refreshed: [milk]))
        #expect(model.results { _ in false } == [milk])
    }

    @Test func onlyMineSearchIsIndependentOfPublicCacheAndHistory() async {
        let own = Product(id: "mine", name: "Хлеб", isMine: true)
        let dish = Product(id: "dish", name: "Хлеб", isMine: true, recipeId: "recipe")
        let archived = Product(id: "snapshot", name: "Хлеб", externalSource: "recipe-snapshot", isMine: true)
        let source = Catalog(saved: [bread, archived], remote: [bread, own, dish, archived])
        await model.loadRecent(from: History(entries: [entry(bread), entry(archived)]))
        #expect(model.results { _ in false } == [bread])
        model.onlyMine = true
        await model.search("", in: source)
        #expect(model.results { _ in false } == [own, dish])
        model.query = "Хлеб"
        #expect(model.results { _ in false }.isEmpty)
        await model.search(model.term, in: source)
        #expect(model.results { _ in false } == [own, dish])
        #expect(await source.ownRequests == ["", "Хлеб"])
        #expect(await source.requests.isEmpty)
        model.onlyMine = false
        #expect(model.results { _ in false } == [bread])
    }

    @Test func pendingDishesRemainVisibleWhenOwnedSearchFails() async {
        let pending = Product(id: "offline-recipe:1", name: "Каша", isMine: true)
        let source = Catalog(saved: [bread], pending: [pending, milk])
        model.onlyMine = true
        model.query = "каша"
        await model.search(model.term, in: source)
        #expect(model.results { _ in false } == [pending])
        #expect(!model.isLoading)
    }

    @Test func editedRecipeUpdatesHistoryAndResults() async {
        let model = FoodSearchModel(entries: [entry(bread)], cache: ProductSearchCache(), debounce: .zero)
        var edited = bread
        edited.caloriesPer100g = 225
        model.query = "Хлеб"
        await model.search(model.term, in: Catalog(remote: [bread]))
        model.replaceProduct(edited)
        #expect(model.results { _ in false } == [edited])
        model.query = ""
        #expect(model.results { _ in false } == [edited])
    }

    @Test func scannerKeepsEntryContextAcrossManualInputUntilDismissal() {
        let scanner = FoodSearchScanner(opensScanner: true)
        #expect(scanner.showsEntryCamera)
        scanner.showManualInput()
        #expect(scanner.showsManualBarcode && !scanner.showsCamera)
        scanner.showCamera()
        var closed = false
        scanner.dismiss { closed = true }
        #expect(closed)
        scanner.completed()
        scanner.showCamera()
        scanner.dismiss { Issue.record("Closing an in-search camera must preserve the search") }
        #expect(!scanner.showsCamera)
    }

    private func entry(_ product: Product) -> Entry {
        Entry(id: product.id, grams: 100, date: "2026-12-12", product: product)
    }

    private struct History: FoodHistoryReading {
        let entries: [Entry]
        var refreshed: [Product]?
        func cachedHistory() async -> [Product] { [] }
        func diaryEntries(through today: String) async -> [Entry] { entries }
        func refreshedHistory(through today: String) async throws -> [Product]? { refreshed }
    }

    private actor Catalog: FoodCatalogSearching {
        let cacheOwner: String? = "fixture"
        private let local: FoodSearchSnapshot
        private let remote: [Product]?
        private let offline: Bool
        private(set) var requests: [String] = []
        private(set) var ownRequests: [String] = []

        init(saved: [Product] = [], pending: [Product] = [], remote: [Product]? = nil, offline: Bool = false) {
            local = FoodSearchSnapshot(saved: saved, pending: pending)
            self.remote = remote
            self.offline = offline
        }

        func isOffline() async -> Bool { offline }
        func snapshot(for query: String) async -> FoodSearchSnapshot { local }
        func fetchMine(_ query: String) async throws -> [Product] {
            ownRequests.append(query)
            guard let remote else { throw URLError(.timedOut) }
            return remote
        }

        func fetch(_ query: String) async throws -> [Product] {
            requests.append(query)
            guard let remote else { throw URLError(.timedOut) }
            return remote
        }
    }
}
