import XCTest

@MainActor
final class LargeCaptureTests: LargeTextCase {
    func testReadLabelAndApplyNutrition() {
        let app = launchLarge(["-labelFixture"], expert: true)
        tap(app.buttons["tracker.openScanner"], in: app)
        let back = app.buttons["barcode.camera.back"]
        let manual = app.buttons["barcode.camera.manual"]
        XCTAssertTrue(manual.waitForExistence(timeout: 8))
        XCTAssertTrue(back.isHittable)
        XCTAssertLessThanOrEqual(back.frame.maxX, manual.frame.minX)
        capture(app, "Camera")
        let apply = app.buttons["camera.applyNutrition"]
        reveal(apply, in: app)
        XCTAssertTrue((apply.value as? String)?.contains("245") == true)
        XCTAssertTrue(manual.isHittable)
        capture(app, "NutritionLabel")
        apply.tap()
        let calories = app.textFields["Калории"]
        reveal(calories, in: app)
        XCTAssertEqual(calories.value as? String, "245")
        capture(app, "NutritionFromCamera")
    }

    func testReadFullBarcodeAndOpenServing() {
        let app = launchLarge([], expert: true)
        tap(app.buttons["tracker.openScanner"], in: app)
        tap(app.buttons["barcode.camera.manual"], in: app)
        let field = app.textFields["barcode-input"]
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 6))
        field.typeText("0012345678901")
        XCTAssertEqual(field.value as? String, "0012345678901")
        XCTAssertLessThanOrEqual(field.frame.maxY, app.keyboards.firstMatch.frame.minY + 2)
        capture(app, "BarcodeEntry")
        let result = app.buttons["barcode.lookup.result"]
        reveal(result, in: app)
        XCTAssertTrue(app.buttons["barcode.lookup.back"].isHittable)
        capture(app, "BarcodeResult")
        result.tap()
        XCTAssertTrue(app.textFields["foodAmount"].waitForExistence(timeout: 6))
    }

    func testVoiceConsentAndTypedReview() {
        // The default diary already contains the same 150 g of buckwheat.
        let app = launchLarge(["-voiceReviewFixture", "-emptyHistoryFixture"], expert: true)
        let entry = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Гречка", "150"))
        XCTAssertEqual(entry.count, 0)
        tap(app.buttons["tracker.voice"], in: app)
        let allow = app.buttons["ai.allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Остановить запись"].exists)
        capture(app, "VoiceConsent")
        reveal(app.staticTexts["ai.training.description"], in: app)
        capture(app, "VoiceTraining")
        reveal(allow, in: app)
        XCTAssertTrue(app.buttons["ai.decline"].exists)
        capture(app, "VoiceConsentActions")
        allow.tap()

        let stop = app.buttons["Остановить запись"]
        if !stop.exists {
            let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
            if alert.waitForExistence(timeout: 2) {
                let allowMic = alert.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "Разрешить"])).firstMatch
                if allowMic.exists { allowMic.tap() }
            }
        }
        XCTAssertTrue(stop.waitForExistence(timeout: 8))
        XCTAssertTrue(stop.isHittable)
        XCTAssertTrue(app.buttons["Ввести текст"].isHittable)
        capture(app, "VoiceRecording")
        app.buttons["Ввести текст"].tap()
        let input = app.descendants(matching: .any)["Описание приёма пищи"].firstMatch
        tap(input, in: app)
        input.typeText("grechka 150")
        capture(app, "VoiceTextInput")
        tap(app.buttons["Разобрать текст"], in: app)
        XCTAssertTrue(app.buttons["Найти продукт"].waitForExistence(timeout: 8))
        capture(app, "VoiceReview")
        reveal(app.buttons["Редактировать порцию"], in: app)
        capture(app, "VoiceMatched")
        reveal(app.buttons["Найти продукт"], in: app)
        capture(app, "VoiceUnmatched")
        let remove = app.buttons.matching(identifier: "Убрать продукт").element(boundBy: 1)
        tap(remove, in: app)
        let save = app.buttons["voice.save"]
        reveal(save, in: app)
        XCTAssertTrue(save.isEnabled)
        capture(app, "VoiceReviewActions")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.buttons["tracker.voice"].isHittable)
        XCTAssertTrue(entry.firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(entry.count, 1)
    }
}
