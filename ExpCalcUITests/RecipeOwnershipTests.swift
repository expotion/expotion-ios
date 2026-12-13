import XCTest

final class RecipeOwnershipTests: XCTestCase {
    @MainActor
    private func openSearch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-recipeOwnershipFixture", "-expcalc.proMode", "NO"]
        app.launch()
        app.buttons["meal.add.breakfast"].tap()
        XCTAssertTrue(app.textFields["foodSearch"].waitForExistence(timeout: 8))
        return app
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    private func revealComposition(in app: XCUIApplication) {
        let row = app.buttons["recipe.ingredient.buckwheat"]
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        if !row.isHittable || app.keyboards.firstMatch.exists {
            app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.54))
                .press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.19)))
        }
        XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    @MainActor
    func testEditMyProductWithoutCreatingACopy() {
        let app = openSearch()
        app.segmentedControls["food.onlyMine"].buttons["Мои"].tap()
        let row = app.buttons["food.result.milk"]
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()
        let badge = app.buttons["product.mine"]
        XCTAssertTrue(badge.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["product.editPencil"].exists)
        XCTAssertFalse(app.buttons["food.editCopy"].exists)
        badge.tap()
        let name = app.textFields["newProduct.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Молоко 2,5%")
        name.tap()
        name.typeText(" QA")
        let save = app.buttons["saveNewProduct"]
        if !save.isHittable { app.swipeUp() }
        if !save.isHittable { app.swipeUp() }
        save.tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["Молоко 2,5% QA"].waitForExistence(timeout: 6))
        XCTAssertTrue(badge.exists)
        capture(app, "Свой продукт после редактирования")
    }

    @MainActor
    func testOwnDishSearchIngredientsAndEditor() {
        let app = openSearch()
        let quick = app.buttons["food.quick.buckwheat"]
        XCTAssertTrue(quick.waitForExistence(timeout: 8))
        quick.tap()
        let grams = app.textFields["food.quick.amount"]
        XCTAssertTrue(grams.waitForExistence(timeout: 5))
        grams.tap()
        grams.typeText("100")
        app.buttons["food.quick.add"].tap()
        XCTAssertTrue(app.buttons["food.basket.calories"].waitForExistence(timeout: 5))

        let mine = app.segmentedControls["food.onlyMine"].buttons["Мои"]
        XCTAssertTrue(mine.waitForExistence(timeout: 5))
        mine.tap()
        let dish = app.buttons["food.result.mine"]
        XCTAssertTrue(dish.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["food.result.milk"].exists)
        XCTAssertFalse(app.buttons["food.result.buckwheat"].exists)
        XCTAssertFalse(app.buttons["food.result.shared"].exists)
        capture(app, "Только мои продукты и блюда")
        dish.tap()
        let badge = app.buttons["recipe.mine"]
        XCTAssertTrue(badge.waitForExistence(timeout: 8))
        let amount = app.textFields["foodAmount"]
        amount.tap()
        amount.typeText("150")
        revealComposition(in: app)
        XCTAssertTrue(app.buttons["recipe.edit"].exists)
        capture(app, "Блюдо автора и состав")
        app.buttons["recipe.ingredient.buckwheat"].tap()
        XCTAssertTrue(app.staticTexts["Продукт"].firstMatch.waitForExistence(timeout: 8))
        app.buttons["food.close"].firstMatch.tap()
        XCTAssertTrue(badge.wait(for: \.isHittable, toEqual: true, timeout: 5))
        badge.tap()
        let name = app.textFields["recipe.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        XCTAssertEqual(name.value as? String, "Гречка с молоком")
        XCTAssertTrue(app.buttons["Заменить продукт"].firstMatch.exists)
        XCTAssertTrue(app.textFields["food.quick.amount"].firstMatch.exists)
        capture(app, "Редактирование своего блюда")
        name.tap()
        name.typeText(" 2")
        name.typeText("\n")
        XCTAssertTrue(name.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Гречка с молоком 2"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(amount.value as? String, "150")
    }

    @MainActor
    func testOtherDishShowsIngredientsWithoutEditing() {
        let app = openSearch()
        XCTAssertEqual(app.staticTexts["food.resultsHeading"].label, "История продуктов")
        app.textFields["foodSearch"].typeText("milk")
        XCTAssertEqual(app.staticTexts["food.resultsHeading"].label, "Поиск")
        XCTAssertTrue(app.segmentedControls["food.onlyMine"].buttons["Все"].isSelected)
        capture(app, "Поиск с фильтром")
        let dish = app.buttons["food.result.shared"]
        XCTAssertTrue(dish.waitForExistence(timeout: 8))
        dish.tap()
        revealComposition(in: app)
        XCTAssertFalse(app.buttons["recipe.mine"].exists)
        XCTAssertFalse(app.buttons["recipe.edit"].exists)
        capture(app, "Состав чужого блюда")
    }
    @MainActor
    func testRecipeIngredientSearchEditReplaceAndRemove() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "NO"]
        app.launch()
        app.buttons["meal.add.breakfast"].tap()
        let recipe = app.buttons["food.mode.recipe"]
        XCTAssertTrue(recipe.waitForExistence(timeout: 5))
        if !recipe.isHittable { app.buttons["food.mode.voice"].swipeLeft() }
        recipe.tap()
        let find = app.buttons["Найти продукт"]
        XCTAssertTrue(find.waitForExistence(timeout: 5))
        find.tap()

        let search = app.textFields["ingredient.foodSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("grech")
        app.buttons["ingredient.plus"].tap()
        let name = app.textFields["newProduct.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "grech")
        app.buttons["Закрыть"].firstMatch.tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 4))
        let product = app.buttons["food.result.buckwheat"].firstMatch
        XCTAssertTrue(product.waitForExistence(timeout: 5))
        product.tap()

        let edit = app.buttons["Редактировать порцию"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        let inline = app.textFields["food.quick.amount"].firstMatch
        XCTAssertTrue(inline.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Уточнить порцию"].exists)
        inline.tap()
        inline.typeText("125")
        XCTAssertTrue(app.staticTexts["125 г сырья"].waitForExistence(timeout: 4))
        inline.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3))
        edit.tap()
        let grams = app.textFields["foodAmount"]
        XCTAssertTrue(grams.waitForExistence(timeout: 5))
        grams.tap()
        grams.typeText("250")
        let save = app.buttons["saveFoodAmount"]
        if !save.isHittable { app.swipeUp() }
        save.tap()
        let total = app.staticTexts["250 г сырья"]
        XCTAssertTrue(total.waitForExistence(timeout: 5))

        app.buttons["Заменить продукт"].tap()
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        let replacement = app.buttons["food.result.buckwheat-dry"].firstMatch
        XCTAssertTrue(replacement.waitForExistence(timeout: 6))
        replacement.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
        let replaced = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Гречка сухая")).firstMatch
        XCTAssertTrue(replaced.waitForExistence(timeout: 5))
        XCTAssertTrue(total.exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "RecipeIngredient"
        shot.lifetime = .keepAlways
        add(shot)

        app.buttons["Убрать продукт"].tap()
        XCTAssertTrue(find.waitForExistence(timeout: 4))
        XCTAssertFalse(edit.exists)
        XCTAssertFalse(total.exists)
    }
}
