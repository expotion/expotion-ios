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
    }
}
