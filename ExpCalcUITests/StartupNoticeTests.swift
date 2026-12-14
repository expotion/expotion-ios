import XCTest

final class StartupNoticeTests: XCTestCase {
    @MainActor func testStaticNoticeClosesUntilColdStart() {
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "NO", "-startupNoticeFixture"]
        for _ in 0..<2 {
            app.launch()
            let close = app.buttons["startup.close"]
            XCTAssertTrue(close.waitForExistence(timeout: 10))
            XCTAssertLessThan(close.frame.width, 100)
            XCTAssertTrue(app.webViews.staticTexts["Дневник доступен."].waitForExistence(timeout: 5))
            XCTAssertLessThan(app.webViews.firstMatch.frame.height, 200)
            XCTAssertFalse(app.staticTexts["Script ran"].exists)
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 3))
            XCUIDevice.shared.press(.home)
            app.activate()
            app.tabBars.buttons["Профиль"].tap()
            XCTAssertFalse(close.exists)
            app.terminate()
        }
    }
}
