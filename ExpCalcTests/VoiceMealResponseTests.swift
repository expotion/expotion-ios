import Foundation
import Testing
@testable import ExpCalc

struct VoiceMealResponseTests {
    @Test func highlightsAtMostThreeUnconfirmedWords() {
        let text = "Я съел две порции плова"
        let dictating = VoiceTranscriptText.split(text, committed: "Я съел", isDictating: true)
        #expect(dictating.stable == "Я съел ")
        #expect(dictating.changing == "две порции плова")

        let committed = VoiceTranscriptText.split(text, committed: text, isDictating: true)
        #expect(committed.stable == text)
        #expect(committed.changing.isEmpty)

        let finished = VoiceTranscriptText.split(text, committed: "Я съел", isDictating: false)
        #expect(finished.stable == text)
        #expect(finished.changing.isEmpty)

        let firstUpdate = VoiceTranscriptText.split(text, committed: "", isDictating: true)
        #expect(firstUpdate.stable == "Я съел ")
        #expect(firstUpdate.changing == "две порции плова")

        let partial = VoiceTranscriptText.split(text, committed: "Я съел две", isDictating: true)
        #expect(partial.changing == "порции плова")
    }

    @Test func transcriptPreservesSpacingAndRecognizerReplacements() {
        let text = "🍎  яблоко, две  груши "
        let joined = VoiceTranscriptText.split(text, committed: "🍎  яблоко", isDictating: true)
        #expect(joined.stable == "🍎  яблоко")
        #expect(joined.changing == ", две  груши ")

        let replaced = VoiceTranscriptText.split(text, committed: "🍎  киви", isDictating: true)
        #expect(replaced.stable == "🍎  ")
        #expect(replaced.changing == "яблоко, две  груши ")

        let trailing = VoiceTranscriptText.split("плов  ", committed: "плов", isDictating: true)
        #expect(trailing.stable == "плов  ")
        #expect(trailing.changing.isEmpty)
    }

    @Test func decodesRecognizedFoodsWithAndWithoutWeight() throws {
        let payload = Data("""
            {"transcript":"Ладно, я съел яблоко и 200 граммов плова.",
             "items":[{"name":"Яблоко","grams":null,"cookingMethod":null},
                      {"name":"Плов","grams":200,"cookingMethod":null}]}
            """.utf8)
        let result = try JSONDecoder().decode(VoiceMeal.self, from: payload)
        #expect(result.items.map(\.name) == ["Яблоко", "Плов"])
        #expect(result.items.map(\.grams) == [nil, 200])
    }

    @Test func decodesSpokenUnitsAlongsideExplicitGrams() throws {
        let payload = Data("""
            {"transcript":"Две порции плова, всего 300 граммов, и стакан сока.",
             "items":[{"name":"Плов","grams":300,"quantity":2,"unit":"portion","cookingMethod":null},
                      {"name":"Сок","grams":null,"quantity":1,"unit":"glass","cookingMethod":null}]}
            """.utf8)
        let result = try JSONDecoder().decode(VoiceMeal.self, from: payload)
        #expect(result.items.map(\.quantity) == [2, 1])
        #expect(result.items.map(\.unit) == ["portion", "glass"])
        #expect(result.items.map(\.grams) == [300, nil])
    }

    @Test func convertsOnlyWhenTheProductHasAnUnambiguousServing() {
        let portion = ProductServing(key: "portion", quantity: 1, grams: 150)
        var product = Product(id: "pilaf", name: "Плов", serving: portion)
        #expect(VoiceMealUnit.portion.grams(for: 2, in: product) == 300)
        #expect(VoiceMealUnit.ml.grams(for: 100, in: product) == nil)
        product.servings = [ProductServing(key: "portion", quantity: 1, grams: 250)]
        #expect(VoiceMealUnit.portion.grams(for: 2, in: product) == nil)

        let juice = Product(id: "juice", name: "Сок", serving: ProductServing(key: "ml", quantity: 200, grams: 210))
        #expect(VoiceMealUnit.ml.grams(for: 100, in: juice) == 105)
    }

    @Test func acceptsATranscriptWithoutFood() throws {
        let payload = Data(#"{"transcript":"Привет, как дела?","items":[]}"#.utf8)
        let result = try JSONDecoder().decode(VoiceMeal.self, from: payload)
        #expect(result.items.isEmpty)
    }
}
