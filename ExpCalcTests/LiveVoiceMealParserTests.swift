import Testing
@testable import ExpCalc

struct LiveVoiceMealParserTests {
    @Test
    func parsesSuccessiveProductsAsTheTranscriptGrows() {
        let first = LiveVoiceMealParser.parse("Двести граммов гречки и")
        #expect(first.map(\.query) == ["гречки"])
        #expect(first.map(\.grams) == [200])

        let full = LiveVoiceMealParser.parse("Двести граммов гречки и сто пятьдесят граммов курицы")
        #expect(full.map(\.query) == ["гречки", "курицы"])
        #expect(full.map(\.grams) == [200, 150])
    }

    @Test
    func separatesSpokenUnitsFromMass() {
        let rows = LiveVoiceMealParser.parse("Молоко 250 мл и йогурт две порции")
        #expect(rows.map(\.amount) == [250, 2])
        #expect(rows.map(\.unit) == [.milliliters, .portions])
        #expect(rows.allSatisfy { $0.grams == nil })
    }
}
