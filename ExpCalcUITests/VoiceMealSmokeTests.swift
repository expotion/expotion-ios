import XCTest

final class VoiceMealSmokeTests: XCTestCase {
    @MainActor
    func testFirstTapStartsVoiceRecording() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()

        let voice = app.buttons["Заполнить голосом"]
        XCTAssertTrue(voice.waitForExistence(timeout: 8))
        voice.tap()
        app.switches["ai.training"].firstMatch.tap()
        app.buttons["ai.allow"].tap()

        let stop = app.buttons["Остановить запись"]
        if !stop.exists {
            let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
            if alert.waitForExistence(timeout: 2) {
                let allow = alert.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "Разрешить"])).firstMatch
                if allow.exists { allow.tap() }
            }
        }
        XCTAssertTrue(stop.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Запись голосом"].exists)
        XCTAssertFalse(app.buttons["Начать запись"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["Определяем продукт"].firstMatch.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Убрать продукт"].exists)
        let recording = XCTAttachment(screenshot: app.screenshot())
        recording.name = "VoiceLocalOnly"
        recording.lifetime = .keepAlways
        add(recording)
    }

    @MainActor
    func testDirectVoiceSave() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-voiceReviewFixture", "-expcalc.proMode", "NO"]
        app.launch()
        app.buttons["meal.add.breakfast"].tap()
        app.buttons["food.mode.voice"].tap()
        let allow = app.buttons["ai.allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 5))
        let title = app.staticTexts["Разрешить обработку с помощью ИИ?"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(title.frame.midY, app.frame.height * 0.4)
        XCTAssertFalse(allow.isEnabled)
        app.switches["ai.training"].firstMatch.tap()
        allow.tap()
        XCTAssertTrue(app.buttons["Остановить запись"].waitForExistence(timeout: 8))
        app.buttons["Ввести текст"].tap()
        let field = app.descendants(matching: .any)["Описание приёма пищи"].firstMatch
        field.tap()
        field.typeText("grechka 150")
        app.buttons["Разобрать текст"].tap()
        XCTAssertTrue(app.buttons["Найти продукт"].waitForExistence(timeout: 6))
        app.buttons.matching(identifier: "Убрать продукт").element(boundBy: 1).tap()
        app.buttons["voice.save"].tap()
        let meal = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Гречка", "150")).firstMatch
        XCTAssertTrue(meal.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["meal.add.breakfast"].isHittable)
    }

    @MainActor
    func testReviewMatchedAndUnknownProducts() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-voiceReviewFixture", "-expcalc.proMode", "NO"]
        app.launch()
        app.buttons["meal.add.breakfast"].tap()
        app.buttons["food.mode.voice"].tap()
        XCTAssertTrue(app.buttons["ai.allow"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Остановить запись"].exists)
        app.buttons["ai.decline"].tap()
        app.buttons["food.mode.voice"].tap()
        app.switches["ai.training"].firstMatch.tap()
        app.buttons["ai.allow"].tap()
        XCTAssertTrue(app.buttons["Остановить запись"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Записать голосом"].exists)
        let recording = XCTAttachment(screenshot: app.screenshot())
        recording.name = "VoiceFromSearch"
        recording.lifetime = .keepAlways
        add(recording)
        app.buttons["Ввести текст"].tap()
        let field = app.descendants(matching: .any)["Описание приёма пищи"].firstMatch
        field.tap()
        field.typeText("grechka 150")
        app.buttons["Разобрать текст"].tap()
        let edit = app.buttons["Редактировать порцию"]
        XCTAssertTrue(edit.waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["Найти продукт"].exists)
        XCTAssertEqual(app.buttons.matching(identifier: "Убрать продукт").count, 2)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "VoiceReview"
        shot.lifetime = .keepAlways
        add(shot)
        edit.tap()
        XCTAssertTrue(app.staticTexts["Порция"].waitForExistence(timeout: 4))
        app.buttons["food.close"].tap()
        app.buttons["Найти продукт"].tap()
        let search = app.textFields["voice.foodSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertEqual(search.value as? String, "Чебупели")
        XCTAssertTrue(app.buttons["voice.createProduct"].exists)
        XCTAssertTrue(app.buttons["voice.createRecipe"].exists)
        XCTAssertTrue(app.buttons["voice.close"].exists)
        let replacement = app.buttons["food.result.buckwheat-dry"]
        XCTAssertTrue(replacement.waitForExistence(timeout: 6))
        let lookup = XCTAttachment(screenshot: app.screenshot())
        lookup.name = "VoiceReplacement"
        lookup.lifetime = .keepAlways
        add(lookup)

        app.buttons["voice.plus"].tap()
        let name = app.textFields["newProduct.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Чебупели")
        app.buttons["Закрыть"].firstMatch.tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 4))

        app.buttons["voice.createRecipe"].tap()
        let recipe = app.staticTexts["Новое блюдо"]
        XCTAssertTrue(recipe.waitForExistence(timeout: 5))
        app.buttons["Закрыть"].firstMatch.tap()
        XCTAssertTrue(recipe.waitForNonExistence(timeout: 4))
        XCTAssertEqual(search.value as? String, "Чебупели")

        replacement.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Гречка сухая")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Найти продукт"].exists)
        XCTAssertEqual(app.buttons.matching(identifier: "Редактировать порцию").count, 2)
        XCTAssertTrue(app.buttons["voice.save"].isEnabled)
        let ready = XCTAttachment(screenshot: app.screenshot())
        ready.name = "VoiceReady"
        ready.lifetime = .keepAlways
        add(ready)
        app.buttons.matching(identifier: "Редактировать порцию").element(boundBy: 1).tap()
        let grams = app.textFields["foodAmount"]
        XCTAssertTrue(grams.waitForExistence(timeout: 4))
        XCTAssertEqual(grams.value as? String, "40")
        app.buttons["food.close"].tap()
        let supplement = app.buttons["Дополнить"]
        XCTAssertTrue(supplement.waitForExistence(timeout: 4))
        XCTAssertEqual(supplement.frame.height, app.buttons["voice.save"].frame.height, accuracy: 0.5)
        supplement.tap()
        XCTAssertTrue(app.buttons["Остановить запись"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Записать голосом"].exists)
        XCTAssertEqual(app.buttons.matching(identifier: "Убрать продукт").count, 2)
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
