import Testing
@testable import ExpCalc

struct LabelNutritionTests {
    @Test func russianPackageWithDecimalCommasAndEnergyPair() {
        let result = LabelNutrition.parse([
            "Пищевая ценность на 100 г продукта",
            "Белки — 12,5 г, жиры — 3,2 г, углеводы — 25 г",
            "в том числе сахара 8 г",
            "Энергетическая ценность 750 кДж / 179 ккал"
        ])
        #expect(result == LabelNutrition(calories: 179, protein: 12.5, fat: 3.2, carbs: 25))
    }

    @Test func readsSecondColumnAndSkipsDailyPercentages() {
        let result = LabelNutrition.parse([
            "Per serving (30g) / per 100g / % RI",
            "Energy 314 kJ 75 kcal 1046 kJ 250 kcal 12%",
            "Total fat 3g 10g 14%",
            "of which saturated fat 1g 3g 15%",
            "Carbohydrate 9g 30g 12%",
            "Sugars 6g 20g 22%",
            "Protein 3.6g 12.0g 24%"
        ])
        #expect(result == LabelNutrition(calories: 250, protein: 12, fat: 10, carbs: 30))
    }

    @Test func readsFirstColumnWithoutGuessingMissingCells() {
        let result = LabelNutrition.parse([
            "На 100 г / на порцию (50 г)",
            "Калории 202 101",
            "Жиры, г 10 5",
            "Белки 5 г",
            "Углеводы 18,0 г 9,0 г"
        ])
        #expect(result == LabelNutrition(calories: 202, fat: 10, carbs: 18))
    }

    @Test func ignoresServingOnlyAndOtherMeasurementBases() {
        for header in ["Per serving", "на 100 мл", "на 1100 г", "Масса нетто 100 г", "Serving size 100g", ""] {
            let result = LabelNutrition.parse([header, "216 kcal", "Protein 10g", "Fat 8g", "Carbs 26g"])
            #expect(result == LabelNutrition())
        }
    }

    @Test func rejectsInvalidOrAmbiguousValues() {
        let result = LabelNutrition.parse([
            "На 100 г", "Энергетическая ценность 3900 кДж / 932 ккал", "Белки 101 г",
            "Жиры < 0,1 г", "Углеводы 45 г 15 г"
        ])
        #expect(result == LabelNutrition())
    }

    @Test func recognizesSeparatedCellsAndHonorsLimits() {
        let result = LabelNutrition.parse(["На 1ОО г", "Energy", "3765 kJ / 900 kcal", "Жиры", "100 г", "Белки 0 г", "Углеводы 0 г"])
        #expect(result == LabelNutrition(calories: 900, protein: 0, fat: 100, carbs: 0))
    }

    @Test func readsEnergyWhenUnitsPrecedeValues() {
        let kcalFirst = LabelNutrition.parse(["Калорийность на 100 г, ккал/кДж 120/502"])
        let joulesFirst = LabelNutrition.parse(["Per 100g", "Energy kJ/kcal 502/120"])
        #expect(kcalFirst.calories == 120)
        #expect(joulesFirst.calories == 120)
    }

    @Test func skipsServingSizeAndStopsAtNextSection() {
        let result = LabelNutrition.parse(["Serving size 25 g", "Per 100 grams", "Protein 17.4 g", "Per serving", "Fat 7g"])
        #expect(result == LabelNutrition(protein: 17.4))
    }

    @Test func doesNotPromoteSubcategoriesOrKilojoules() {
        let result = LabelNutrition.parse(["Per 100g", "Energy 500 kJ", "Saturated fat 2g", "Sugars 8g", "Protein 6g"])
        #expect(result == LabelNutrition(protein: 6))
    }
}
