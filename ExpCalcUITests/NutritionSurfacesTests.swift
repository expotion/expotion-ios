import XCTest

final class NutritionSurfacesTests: XCTestCase {
    @MainActor
    func testActivityCanBeEnabledAndDisabledInProfile() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()

        let profile = app.buttons["tracker.tab.profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 8))
        profile.tap()

        let setting = app.switches["profile.nutritionActivity"]
        XCTAssertTrue(setting.waitForExistence(timeout: 8))
        let control = setting.switches.firstMatch
        XCTAssertTrue(control.exists)
        if setting.value as? String == "1" { control.tap() }
        XCTAssertEqual(setting.value as? String, "0")
        control.tap()
        XCTAssertEqual(setting.value as? String, "1")
        control.tap()
        XCTAssertEqual(setting.value as? String, "0")
    }
}
