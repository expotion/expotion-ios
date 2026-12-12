import Foundation
import Testing
@testable import ExpCalc

struct ProductSearchTests {
    @Test func keepsRecentProductsAboveCatalogWithoutDuplicates() {
        let recent = Product(id: "recent", name: "Молоко", barcode: "1234")
        let duplicate = Product(id: "catalog:1234", name: "Молоко", barcode: "1234")
        let other = Product(id: "other", name: "Молоко топлёное")
        let unmatched = Product(id: "bread", name: "Хлеб")
        #expect(mergeProductSearch(recent: [unmatched, recent], catalog: [duplicate, other], query: "  МоЛоКо  ") == [recent, other])
    }

    @Test func emptyQueryKeepsRecentAndUnmatchedQueryKeepsCatalog() {
        let recent = Product(id: "recent", name: "Хлеб")
        let catalog = Product(id: "catalog:1234", name: "Молоко")
        #expect(mergeProductSearch(recent: [recent], catalog: [catalog], query: "  ") == [recent])
        #expect(mergeProductSearch(recent: [recent], catalog: [catalog], query: "молоко") == [catalog])
    }

    @Test func decodesLegacyNullNutrition() throws {
        let json = Data(#"{"id":"old","name":"Молоко","caloriesPer100g":null,"proteinPer100g":null}"#.utf8)
        let product = try JSONDecoder().decode(Product.self, from: json)
        #expect(product.caloriesPer100g == nil)
        #expect(mergeProductSearch(recent: [product], catalog: [], query: "молоко") == [product])
    }

    @Test func acceptsRussianDecimalInputAndRejectsNonFiniteValues() {
        #expect(DiaryDay.number(" 72,5 ") == 72.5)
        #expect(DiaryDay.number("nan") == nil)
        #expect(DiaryDay.number("inf") == nil)
    }
}

@MainActor
struct ProductSearchCacheTests {
    private let milk = Product(id: "milk", name: "Молоко", brand: "Ферма")
    private let flour = Product(id: "flour", name: "Мука")

    @Test func previewsTypingBackspacingAndExactRepeats() {
        let cache = ProductSearchCache()
        cache.store([milk, flour], query: "М", userID: "one")
        #expect(cache.preview("мол", userID: "one") == [milk])
        #expect(cache.preview("хлеб", userID: "one").isEmpty)
        cache.store([milk], query: "молоко", userID: "one")
        #expect(cache.preview("мол", userID: "one") == [milk])
        #expect(cache.preview("МОЛОКО", userID: "one") == [milk])
        cache.store([], query: "МОЛОКО", userID: "one")
        #expect(cache.preview("молоко", userID: "one").isEmpty)
    }

    @Test func rejectsUnrelatedAccountsAndClearsOnLogout() {
        let cache = ProductSearchCache()
        cache.store([milk], query: "молоко", userID: "one")
        #expect(cache.preview("молоко", userID: "two").isEmpty)
        #expect(cache.preview("молоко", userID: nil).isEmpty)
        cache.store([flour], query: "мука", userID: "two")
        #expect(cache.preview("молоко", userID: "one").isEmpty)
        cache.clear()
        #expect(cache.preview("мука", userID: "two").isEmpty)
    }

    @Test func expiredMatchesAndBarcodeNeverUsed() {
        let cache = ProductSearchCache()
        let start = ContinuousClock.now
        cache.store([milk], query: "молоко", userID: "one", now: start)
        #expect(cache.preview("молоко", userID: "one", now: start.advanced(by: .seconds(600))).isEmpty)
        let product = Product(id: "numeric", name: "12345678")
        cache.store([product], query: "123", userID: "one")
        #expect(cache.preview("12345678", userID: "one").isEmpty)
    }
}
