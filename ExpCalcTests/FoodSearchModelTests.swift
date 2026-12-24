import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct FoodSearchModelTests {
    private let milk = Product(id: "milk", name: "Молоко", barcode: "00123456")
    private let bread = Product(id: "bread", name: "Хлеб")
    private let model = FoodSearchModel(cache: ProductSearchCache(), debounce: .zero)

    @Test func searchExcludesOnlyTrailingPortions() async {
        let source = Catalog(remote: [bread])
        for suffix in ["200", "200.", "200г", "200 г.", "200гр", "0,2 кг", "200 g", "200 grams"] {
            model.query = " Фрикасе  из кролика " + suffix
            #expect(model.term == "Фрикасе из кролика")
            #expect(model.input.portion?.draft(for: bread).grams == 200)
        }
        await model.search(model.term, in: source)
        #expect(await source.requests == ["Фрикасе из кролика"])
        for name in ["7up", "Молоко 2,5%", "00123456", "0 123456 789012", "Творог 100 г жирный", "200", "Кефир 0", "Хлеб"] {
            model.query = name
            #expect(model.term == name)
            #expect(model.input.portion == nil)
        }
    }

    @Test func previewTracksEditedPortionWithoutChangingCatalogServing() async throws {
        let unit = ProductServing(key: "piece", quantity: 1, grams: 15.5)
        let product = Product(id: "chicken", name: "Куриное филе", caloriesPer100g: 113, proteinPer100g: 23.6,
                              fatPer100g: 1.9, carbsPer100g: 0.4, serving: unit)
        let source = Catalog(remote: [product])
        model.query = "Куриное филе 200"
        await model.search(model.term, in: source)
        for suffix in ["200", "200 г", "200 грамм", "0,2 кг"] {
            model.query = "Куриное филе " + suffix
            let row = try #require(model.results { _ in false }.first)
            let preview = try #require(model.input.portion?.preview(for: row))
            #expect(preview == ProductServing(key: "gram", quantity: 200, grams: 200))
            #expect(row.diaryNutrient(\.caloriesPer100g, grams: preview.grams) == 226)
            #expect(row.diaryNutrient(\.proteinPer100g, grams: preview.grams) == 47.2)
            #expect(row.diaryNutrient(\.fatPer100g, grams: preview.grams) == 3.8)
            #expect(row.diaryNutrient(\.carbsPer100g, grams: preview.grams) == 0.8)
        }
        model.query = "Куриное филе 2 шт"
        let portion = try #require(model.input.portion)
        #expect(portion.preview(for: product) == ProductServing(key: "piece", quantity: 2, grams: 31))
        #expect(portion.preview(for: bread) == nil)
        model.query = "Куриное филе"
        #expect(model.input.portion == nil)
        #expect(model.results { _ in false }.first?.defaultServing == unit)
        #expect(await source.requests == ["Куриное филе"])
    }

    @Test func searchPiecesNeedAnActualUnitWeight() throws {
        var product = bread
        product.serving = ProductServing(key: "each", quantity: 2, grams: 140)
        for suffix in ["1 штука", "2 шт", "2шт.", "2 штуки", "2 pcs", "2 pieces"] {
            let input = FoodSearchInput("Хлеб " + suffix)
            #expect(input.term == "Хлеб")
            let portion = try #require(input.portion)
            let draft = portion.draft(for: product)
            #expect(draft.selected == product.serving)
            #expect(draft.grams == (suffix.hasPrefix("1") ? 70 : 140))
            #expect(portion.draft(for: bread).grams == nil)
            #expect(portion.draft(for: bread).pending == portion)
        }
    }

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
