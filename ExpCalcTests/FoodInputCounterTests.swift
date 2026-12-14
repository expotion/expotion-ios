import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct FoodInputCounterTests {
    @Test func mixedBasketRecordsFirstSuccessEvenWhenRetryingOffline() async throws {
        var methods: [FoodInputMethod] = []
        let basket = MealBasket(inputCounter: FoodInputCounter { methods.append($0) })
        let food = Product(id: "fixture", name: "Рис")
        let first = UUID()
        let second = UUID()
        for source in [first, nil, first, second, nil] {
            basket.add(MealBasket.Item(product: food, grams: 100, sampleID: nil, voiceInputID: source))
        }
        let removed = try #require(basket.items.last)
        basket.remove(removed.id)
        basket.add(food, grams: 50, sampleID: UUID())
        basket.update(basket.items[0].id, grams: 90)
        #expect(methods.isEmpty)
        do {
            try await basket.saveEntries { item in
                guard item.voiceInputID != nil else { throw APIError.invalidRequest }
                return "offline:1"
            } confirm: { _, _ in }
            Issue.record("Expected an interrupted save")
        } catch APIError.invalidRequest {}
        #expect(methods == [.voice])
        for _ in 0..<2 {
            try await basket.saveEntries { _ in "offline:2" } confirm: { _, _ in }
        }
        #expect(methods == [.voice, .manual, .voice, .manual])
    }
}
