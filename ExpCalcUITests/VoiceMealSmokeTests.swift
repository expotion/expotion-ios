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
        XCTAssertTrue(app.descendants(matching: .any)["Определяем продукт"].firstMatch.waitForExistence(timeout: 3))
    }

    @MainActor
    func testReviewMatchedAndUnknownProducts() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-voiceReviewFixture", "-expcalc.proMode", "NO"]
        app.launch()
        app.buttons["meal.add.breakfast"].tap()
        app.buttons["food.mode.voice"].tap()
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
        XCTAssertTrue(app.staticTexts["Выбор продукта"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.textFields["meal.product.lookup"].value as? String, "Чебупели")
    }
}
