#if DEBUG
import Foundation
import Testing
@testable import ExpCalc

struct WatchPortionScaleTests {
    @Test func unrelatedSpokenUnitIsNotUsedAsTheWeightForTheReplacement() {
        let row = WatchFood(id: UUID(), name: "Сок", grams: 400, kcalPer100: 42, saved: false)
        let piece = WatchServing(name: "Штука", grams: 50)
        let toast = WatchChoice(id: UUID(), name: "Тост", brand: nil, kcalPer100: 200, grams: nil, servings: [piece])
        let weight = WatchPortionScale.resolvedWeight(edited: nil, original: row, choice: toast, details: toast)
        #expect(weight == nil)
        #expect(WatchPortionScale(piece).startingGrams(previous: weight) == 50)
    }

    @Test func switchingToPiecesDistinguishesTheDefaultWeightFromSpokenGrams() {
        let piece = WatchPortionScale(.init(name: "Штука", grams: 50))
        #expect(piece.startingGrams(previous: nil) == 50)
        #expect(piece.startingGrams(previous: 100) == 100)
        #expect(piece.startingGrams(previous: 75) == 75)
        #expect(piece.startingGrams(previous: 82) == 50)
        #expect(piece.count(for: 75) == 1.5)
        #expect(piece.grams(for: 0) == 25)
        #expect(piece.grams(for: 2_500) == 100_000)
    }

    @Test func repeatedStepsDoNotAccumulateRoundingError() {
        let piece = WatchPortionScale(.init(name: "Штука", grams: 15.55))
        var weight = piece.grams(for: 1)
        for _ in 1...8 {
            weight = piece.grams(for: piece.count(for: weight) + piece.step)
        }
        #expect(weight == 77.75)
        #expect(piece.count(for: weight) == 5)
        #expect(piece.grams(for: piece.upper) <= 100_000)
        #expect(piece.grams(for: piece.upper + 0.5) == piece.grams(for: piece.upper))
    }

    @Test func gramInputAndInvalidServingFallbackStayBounded() {
        for unit: WatchServing? in [nil, .init(name: "Zero", grams: 0), .init(name: "Invalid", grams: .nan)] {
            let scale = WatchPortionScale(unit)
            #expect(scale.step == 1)
            #expect(scale.grams(for: 0) == 1)
            #expect(scale.grams(for: 140.25) == 140.25)
            #expect(scale.grams(for: 100_001) == 100_000)
        }
    }
}
#endif
