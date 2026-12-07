import Foundation
import Testing
@testable import ExpCalc

struct VoiceMealResponseTests {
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

    @Test func acceptsATranscriptWithoutFood() throws {
        let payload = Data(#"{"transcript":"Привет, как дела?","items":[]}"#.utf8)
        let result = try JSONDecoder().decode(VoiceMeal.self, from: payload)
        #expect(result.items.isEmpty)
    }
}
