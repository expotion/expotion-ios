import XCTest

@MainActor
final class LargeSearchTests: LargeTextCase {
    func testQuickPortionAndEditedWeightReachDiary() {
        let app = launchLarge(expert: true)
        tap(app.buttons["tracker.search"], in: app)
        searchWithGrams(in: app)
        let quick = app.buttons["food.quick.buckwheat"]
        reveal(quick, in: app)
        capture(app, "SearchQuickResult")
        quick.tap()

        let portion = app.textFields["food.quick.amount"]
        reveal(portion, in: app)
        XCTAssertEqual(portion.value as? String, "200")
        let add = app.buttons["food.quick.add"]
        reveal(add, in: app)
        XCTAssertTrue(add.isEnabled)
        capture(app, "SearchQuickPortion")
        add.tap()
        openBasket(in: app)

        let grams = app.textFields["food.basket.grams"].firstMatch
        reveal(grams, in: app)
        XCTAssertEqual(grams.value as? String, "200")
        capture(app, "SearchBasket")
        // The text is right aligned. Put the caret after the last digit.
        grams.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        grams.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "250")
        XCTAssertEqual(grams.value as? String, "250")
        let close = app.buttons["food.basket.close"]
        XCTAssertTrue(close.isHittable)
        capture(app, "SearchBasketEdit")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))

        let calories = app.buttons["food.basket.calories"]
        reveal(calories, in: app)
        XCTAssertEqual(calories.value as? String, "275 ккал")
        tap(app.buttons["food.mealMenu"], in: app)
        tap(app.buttons["Обед"].firstMatch, in: app)
        tap(app.buttons["food.finish"], in: app)
        XCTAssertTrue(app.textFields["foodSearch"].waitForNonExistence(timeout: 6))
        let lunch = app.buttons["meal.lunch"]
        reveal(lunch, in: app)
        expectation(for: NSPredicate(format: "label CONTAINS %@", "275"), evaluatedWith: lunch)
        waitForExpectations(timeout: 6)
    }

    func testClassicPortionAndRemoveLastItem() {
        let app = launchLarge()
        tap(app.buttons["meal.add.breakfast"], in: app)
        searchWithGrams(in: app)
        tap(app.buttons["food.result.buckwheat"], in: app)
        let grams = app.textFields["foodAmount"]
        reveal(grams, in: app)
        XCTAssertEqual(grams.value as? String, "200")
        XCTAssertTrue(app.buttons["food.close"].isHittable)
        capture(app, "SearchProductPortion")
        tap(app.buttons["saveFoodAmount"], in: app)
        openBasket(in: app)

        tap(app.buttons["food.basket.remove"].firstMatch, in: app)
        XCTAssertTrue(app.textFields["food.basket.grams"].firstMatch.waitForNonExistence(timeout: 5))
        reveal(app.staticTexts["Нет продуктов"], in: app)
        capture(app, "SearchEmptyBasket")
        tap(app.buttons["food.basket.close"], in: app)
        let basket = app.buttons["food.basket"]
        reveal(basket, in: app)
        XCTAssertEqual(basket.value as? String, "0")
        XCTAssertFalse(app.buttons["food.basket.calories"].exists)
        tap(app.buttons["food.finish"], in: app)
        XCTAssertTrue(app.textFields["foodSearch"].waitForNonExistence(timeout: 6))
    }

    func testEmptyHistoryAndAuthorMenu() {
        let app = launchLarge(["-emptyHistoryFixture"], expert: true)
        tap(app.buttons["tracker.search"], in: app)
        let empty = app.staticTexts["food.emptyHistory"]
        reveal(empty, in: app)
        capture(app, "SearchEmptyHistory")
        let author = app.buttons["food.onlyMine"]
        tap(author, in: app)
        tap(app.buttons["Мои"].firstMatch, in: app)
        XCTAssertTrue(empty.waitForNonExistence(timeout: 5))
        reveal(author, in: app)
        XCTAssertEqual(author.value as? String, "Мои")
        capture(app, "SearchOwnProducts")
        author.tap()
        tap(app.buttons["Все"].firstMatch, in: app)
        reveal(empty, in: app)
        XCTAssertEqual(author.value as? String, "Все")
    }

    private func searchWithGrams(in app: XCUIApplication) {
        let field = app.textFields["foodSearch"]
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 8))
        expectation(for: NSPredicate { _, _ in
            field.frame.maxY <= keyboard.frame.minY + 2
        }, evaluatedWith: nil)
        waitForExpectations(timeout: 5)
        field.typeText("grech 200")
        let result = app.buttons["food.result.buckwheat"]
        let preview = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "200 г", "220 ккал")
        expectation(for: preview, evaluatedWith: result)
        waitForExpectations(timeout: 6)
    }

    private func openBasket(in app: XCUIApplication) {
        let basket = app.buttons["food.basket"]
        reveal(basket, in: app)
        XCTAssertEqual(basket.value as? String, "1")
        XCTAssertEqual(app.buttons["food.basket.calories"].value as? String, "220 ккал")
        capture(app, "SearchHeader")
        basket.tap()
        XCTAssertTrue(app.buttons["food.basket.close"].waitForExistence(timeout: 5))
    }
}
