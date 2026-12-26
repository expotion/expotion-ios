import Testing
@testable import ExpCalc

struct EnglishVoiceTests {
    @Test func englishOfflineUnitsAndQuantities() {
        let meal = VoiceMeal.local("I ate 150 grams of rice, 2 cups of milk and 0.5 kg apples")
        #expect(meal.items.map(\.name) == ["rice", "milk", "apples"])
        #expect(meal.items.map(\.grams) == [150, nil, 500])
        #expect(meal.items.map(\.quantity) == [nil, 2, nil])
        #expect(meal.items.map(\.unit) == [nil, "cup", nil])
    }

    @Test func distinguishSimilarPrefixes() {
        let meal = VoiceMeal.local("1 glass of water, 2 pieces of toast and 3 portions of soup")
        #expect(meal.items.map(\.unit) == ["glass", "piece", "portion"])
        #expect(meal.items.allSatisfy { $0.grams == nil })
        #expect(VoiceProductMatcher.lookup("Boiled eggs") == "boiled egg")
    }
}
