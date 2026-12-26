import XCTest

final class EnglishLocalizationTests: XCTestCase {
    @MainActor
    func testEnglishFeaturesAndWater() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-expcalcSmokeTest", "-expcalc.proMode", "NO", "-featureFixture", "-verifiedMemberFixture"]
        app.launch()
        let tab = app.tabBars.buttons["Profile"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        let features = app.buttons["profile.proSettings"]
        XCTAssertTrue(features.waitForExistence(timeout: 8))
        XCTAssertTrue(features.label.contains("Features"))
        app.openSettingsRow("profile.proSettings")
        let water = app.switches["feature.water"].firstMatch
        XCTAssertTrue(water.waitForExistence(timeout: 6))
        if !water.isHittable { app.swipeUp() }
        XCTAssertTrue(water.label.contains("Water"))
        let old = water.value as? String
        let toggle = water.switches.firstMatch
        (toggle.exists ? toggle : water).tap()
        XCTAssertEqual(water.value as? String, old == "1" ? "0" : "1")
        (toggle.exists ? toggle : water).tap()
        XCTAssertEqual(water.value as? String, old)
    }
}
