import Testing
@testable import ExpCalc

struct ProductLimitsTests {
    @Test
    func textLimitsMatchTheExamplesAndKeepWholeGraphemes() {
        let title = "фрикассе из кролика в винном соусе с подливой из гуся"
        let brand = "Кабардинобалкарская птицефабрика"
        #expect(title.count == ProductLimits.maxNameLength)
        #expect(brand.count == ProductLimits.maxBrandLength)
        #expect(ProductLimits.name("  \(title) — добавка  ") == title)
        #expect(ProductLimits.brand("   \(brand) и партнёры\n") == brand)
        #expect(ProductLimits.brand("\n \t") == nil)

        let grapheme = "👩🏽‍🍳"
        let unicodeTitle = String(repeating: grapheme, count: ProductLimits.maxNameLength)
        let unicodeBrand = String(repeating: grapheme, count: ProductLimits.maxBrandLength)
        #expect(ProductLimits.name(unicodeTitle + grapheme) == unicodeTitle)
        #expect(ProductLimits.brand(unicodeBrand + grapheme) == unicodeBrand)
    }

    @Test
    func nutritionRejectsOutOfRangeAndNonFiniteValues() {
        #expect(ProductLimits.calories(0) == 0)
        #expect(ProductLimits.calories(900) == 900)
        #expect(ProductLimits.calories(900.001) == nil)
        #expect(ProductLimits.calories(-0.01) == nil)
        #expect(ProductLimits.calories(.infinity) == nil)
        #expect(ProductLimits.macro(0) == 0)
        #expect(ProductLimits.macro(100) == 100)
        #expect(ProductLimits.macro(100.001) == nil)
        #expect(ProductLimits.macro(-0.01) == nil)
        #expect(ProductLimits.macro(.nan) == nil)
        #expect(ProductLimits.validNutrition(calories: 900, protein: 0, fat: 100, carbs: 0))
        #expect(!ProductLimits.validNutrition(calories: 900, protein: nil, fat: 100, carbs: 0))
    }
}
