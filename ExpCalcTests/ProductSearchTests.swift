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
