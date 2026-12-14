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
        XCTAssertTrue(app.descendants(matching: .any)["profile.account"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["profile.activitySettings"].exists)
        app.openSettingsRow("profile.proSettings")
        app.openSettingsRow("profile.activitySettings")

        let setting = app.switches["profile.nutritionActivity"]
        XCTAssertTrue(setting.waitForExistence(timeout: 8))
        let control = setting.switches.firstMatch
        XCTAssertTrue(control.exists)
        if setting.value as? String == "1" { control.tap() }
        XCTAssertEqual(setting.value as? String, "0")
        let activate = app.buttons["profile.activateActivity"]
        XCTAssertTrue(activate.waitForExistence(timeout: 5))
        activate.tap()
        XCTAssertEqual(setting.value as? String, "0")
        control.tap()
        XCTAssertTrue(activate.waitForNonExistence(timeout: 5))
        XCTAssertEqual(setting.value as? String, "1")
        control.tap()
        XCTAssertEqual(setting.value as? String, "0")
        XCTAssertTrue(activate.waitForExistence(timeout: 5))
    }

    @MainActor
    func testNutritionLinksOpenMealSearchAndBarcode() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()

        open("meal", in: app)
        XCTAssertTrue(app.textFields["foodSearch"].waitForExistence(timeout: 8))

        open("barcode", in: app)
        XCTAssertTrue(app.buttons["barcode.camera.manual"].waitForExistence(timeout: 8))

        open("diary", in: app)
        XCTAssertTrue(app.buttons["diary.calendar"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["barcode.camera.manual"].exists)

        open("routine", in: app)
        XCTAssertTrue(app.buttons["routine.add"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testHomeWidgetLinksOpenWeightWaterAndRoutineEditor() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()

        open("weight", in: app)
        XCTAssertTrue(app.textFields["weight.kg"].waitForExistence(timeout: 8))
        open("water", in: app)
        XCTAssertTrue(app.buttons["Настройки воды"].waitForExistence(timeout: 8))
        open("add-routine", in: app)
        XCTAssertTrue(app.textFields["routine.title"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testHomeWidgetMealAndMoreLinks() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "NO"]
        app.launch()

        open("dinner", in: app)
        let menu = app.buttons["food.mealMenu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 8))
        XCTAssertTrue(menu.label.contains("Ужин"))
        open("more", in: app)
        XCTAssertTrue(app.buttons["Записать вес"].waitForExistence(timeout: 8))
    }

    @MainActor
    private func open(_ destination: String, in app: XCUIApplication) {
        app.open(URL(string: "expotion-dev://\(destination)")!)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        if alert.waitForExistence(timeout: 2) {
            let confirmation = alert.buttons.matching(NSPredicate(format: "label IN %@", ["Открыть", "Open"])).firstMatch
            if confirmation.exists { confirmation.tap() }
        }
    }
}
