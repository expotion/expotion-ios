import XCTest

final class VoiceMealSmokeTests: XCTestCase {
    @MainActor
    func testOpensVoiceComposerFromProDiary() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()

        let voice = app.buttons["Заполнить голосом"]
        XCTAssertTrue(voice.waitForExistence(timeout: 8))
        voice.tap()

        let start = app.buttons["Начать запись"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertTrue(start.isEnabled)
        XCTAssertTrue(app.staticTexts["Запись голосом"].exists)
    }
}
