import Testing
@testable import ExpCalc

struct VoiceProductMatcherTests {
    @Test func promotesExactAfterInflectionWithoutDuplicatingCachedRows() {
        let rice = Product(id: "rice", name: "Рис")
        let porridge = Product(id: "porridge", name: "Рисовая каша")
        let ranked = VoiceProductMatcher.ranked([porridge, rice, rice], query: "риса")
        #expect(ranked.map(\.id) == ["rice", "porridge"])
        #expect(VoiceProductMatcher.bestMatch(ranked, query: "риса")?.id == "rice")
    }

    @Test func spokenFormsPreserveDetails() {
        #expect(VoiceProductMatcher.lookup("Куриную грудку") == "куриная грудка")
        #expect(VoiceProductMatcher.lookup("варёные яйца") == "вареное яйцо")
        #expect(VoiceProductMatcher.lookup("молока 2,5%") == "молоко 2.5%")
    }

    @Test func avoidsSimilarWordsAndAmbiguousPreparation() {
        let dishes = [Product(id: "1", name: "Рисовая каша"), Product(id: "2", name: "Овсяная каша")]
        #expect(VoiceProductMatcher.bestMatch(dishes, query: "кашу") == nil)
        #expect(VoiceProductMatcher.bestMatch([Product(id: "3", name: "Сырок")], query: "сыр") == nil)
        #expect(VoiceProductMatcher.bestMatch([Product(id: "4", name: "Суп с курицей")], query: "курица") == nil)
        #expect(VoiceProductMatcher.bestMatch([Product(id: "5", name: "Молоко 3%")], query: "молоко 2%") == nil)
    }
}
