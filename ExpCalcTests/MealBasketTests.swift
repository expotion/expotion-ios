import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct MealBasketTests {
    private let rice = Product(id: "rice", name: "Рис", caloriesPer100g: 130)

    @Test func editsAndDeletionTargetOnePortion() throws {
        let basket = MealBasket()
        basket.add(rice, grams: 50)
        basket.add(rice, grams: 100)
        basket.add(rice, grams: .infinity)
        let first = try #require(basket.items.first)
        basket.update(first.id, grams: 150)
        basket.update(first.id, grams: 0)
        #expect(basket.items.map(\.calories) == [195, 130])
        basket.remove(first.id)
        #expect(basket.items.map(\.grams) == [100])
    }

    @Test func caloriesFollowAllEditedPortionsAndNeverReportPartialTotals() throws {
        let basket = MealBasket()
        basket.add(rice, grams: 50)
        basket.add(rice, grams: 100)
        #expect(basket.calorieTotal == "195")
        let first = try #require(basket.items.first)
        var edited = rice
        edited.caloriesPer100g = 120
        basket.replaceProduct(edited)
        #expect(basket.calorieTotal == "180")
        basket.update(first.id, grams: 150)
        #expect(basket.calorieTotal == "300")
        basket.remove(first.id)
        #expect(basket.calorieTotal == "120")
        basket.add(Product(id: "missing", name: "Каша"), grams: 100)
        #expect(basket.calorieTotal == "—")
    }

    @Test func mixedBasketConfirmsOnlyVoiceRowsAfterRetry() async throws {
        let basket = MealBasket()
        let sample = UUID()
        basket.add(rice, grams: 10, sampleID: sample)
        basket.add(rice, grams: 20)
        basket.add(rice, grams: 30, sampleID: sample)
        do {
            try await basket.saveEntries { item in
                if item.grams == 30 { throw APIError.noReadyRoute }
                return String(Int(item.grams))
            } confirm: { _, _ in Issue.record("Incomplete basket") }
        } catch APIError.noReadyRoute {}
        var confirmations: [UUID: [String]] = [:]
        try await basket.saveEntries { item in
            String(Int(item.grams))
        } confirm: { confirmations[$0] = $1 }
        #expect(confirmations == [sample: ["10", "30"]])
    }

    @Test func retrySkipsConfirmedPortions() async throws {
        let basket = MealBasket()
        for grams in [10.0, 20, 30] { basket.add(rice, grams: grams) }
        var written: [Double] = []
        do {
            try await basket.saveEntries { item in
                #expect(basket.saving)
                if item.grams == 20 { throw APIError.noReadyRoute }
                written.append(item.grams)
                return "first"
            } confirm: { _, _ in Issue.record("Unexpected confirmation") }
            Issue.record("Expected a failed write")
        } catch APIError.noReadyRoute {}
        #expect(!basket.saving)
        #expect(basket.items.map(\.grams) == [20, 30])
        try await basket.saveEntries { written.append($0.grams); return "next" } confirm: { _, _ in Issue.record("Unexpected confirmation") }
        #expect(written == [10, 20, 30])
        #expect(basket.items.isEmpty)
    }
}
