import XCTest

final class FeatureProfileTests: XCTestCase {
    @MainActor
    private func profile(expired: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "NO", "-featureFixture"]
        if expired { app.launchArguments.append("-expiredFeatureFixture") }
        app.launch()
        let tab = app.tabBars.buttons["Профиль"]
        XCTAssertTrue(tab.waitForExistence(timeout: 8))
        tab.tap()
        XCTAssertTrue(app.buttons["profile.proSettings"].waitForExistence(timeout: 8))
        return app
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func showsName(_ name: String, in app: XCUIApplication) -> Bool {
        // SwiftUI can combine the nickname and email into a single row label.
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", name))
            .firstMatch.waitForExistence(timeout: 5)
    }

    @MainActor
    func testNicknameAndCancelDeletion() {
        let app = profile()
        let account = app.descendants(matching: .any)["profile.account"]
        XCTAssertTrue(showsName("Expotion юнит", in: app))
        capture(app, "Профиль")
        account.tap()
        let edit = app.buttons["account.nickname"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
        let alert = app.alerts.firstMatch
        let field = alert.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        let erase = String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Expotion юнит".count)
        field.typeText(erase + "Orbit")
        alert.buttons["Сохранить"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        XCTAssertTrue(showsName("Orbit", in: app))
        let delete = app.buttons["profile.deleteAccount"]
        if !delete.isHittable { app.swipeUp() }
        XCTAssertTrue(delete.wait(for: \.isHittable, toEqual: true, timeout: 5))
        capture(app, "Аккаунт")
        delete.tap()
        let confirmation = app.alerts["Удалить аккаунт?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        XCTAssertTrue(confirmation.buttons["Удалить аккаунт"].exists)
        capture(app, "Подтверждение удаления")
        confirmation.buttons["Отмена"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        XCTAssertTrue(delete.exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(account.waitForExistence(timeout: 5))
        XCTAssertTrue(showsName("Orbit", in: app))
    }

    @MainActor
    func testWeightAndVoiceCanBeDisabledIndependently() {
        let app = profile()
        XCTAssertTrue(app.tabBars.buttons["Дашборд"].exists)
        app.buttons["profile.proSettings"].tap()
        let mode = app.switches["tracker.proMode"].firstMatch
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        capture(app, "Функции")
        for id in ["feature.weight", "feature.voice"] {
            let row = app.switches[id].firstMatch
            if !row.isHittable { app.swipeUp() }
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertEqual(row.value as? String, "1")
            let toggle = row.switches.firstMatch
            (toggle.exists ? toggle : row).tap()
            XCTAssertEqual(row.value as? String, "0")
        }
        app.navigationBars.buttons.firstMatch.tap()
        let diary = app.tabBars.buttons["Дневник"]
        XCTAssertTrue(diary.waitForExistence(timeout: 5))
        XCTAssertFalse(app.tabBars.buttons["Дашборд"].exists)
        diary.tap()
        app.buttons["meal.add.breakfast"].tap()
        XCTAssertTrue(app.buttons["food.mode.barcode"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["food.mode.voice"].exists)
        XCTAssertFalse(app.buttons["food.voice"].exists)
        capture(app, "Поиск без голоса")
    }

    @MainActor
    func testExpiredTrialKeepsDiaryAndClassicSearch() {
        let app = profile(expired: true)
        XCTAssertTrue(app.tabBars.buttons["Дашборд"].waitForNonExistence(timeout: 5))
        app.buttons["profile.proSettings"].tap()
        let basic = app.staticTexts["Базовый доступ"]
        XCTAssertTrue(basic.waitForExistence(timeout: 5))
        capture(app, "Базовый доступ")
        let telegram = app.textFields["feature.telegram"]
        telegram.tap()
        telegram.typeText("orbit_test")
        let save = app.buttons["Сохранить"]
        XCTAssertTrue(save.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
        XCTAssertTrue(basic.exists)
        XCTAssertFalse(app.buttons["Расширенный"].isEnabled)
        app.navigationBars.buttons.firstMatch.tap()
        app.tabBars.buttons["Дневник"].tap()
        app.buttons["meal.add.breakfast"].tap()
        let search = app.textFields["foodSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["food.mode.barcode"].exists)
        XCTAssertFalse(app.buttons["food.mode.voice"].exists)
        XCTAssertFalse(app.buttons["food.openScanner"].exists)
        search.tap()
        search.typeText("grech")
        XCTAssertTrue(app.buttons["food.result.buckwheat"].waitForExistence(timeout: 8))
        capture(app, "Классический поиск")
    }

    @MainActor
    func testRevokeAndRestoreConsent() {
        let app = profile()
        app.buttons["profile.consents"].tap()
        let row = app.switches["consent.privacy"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        capture(app, "Согласия")
        let toggle = row.switches.firstMatch
        (toggle.exists ? toggle : row).tap()
        let alert = app.alerts["Отозвать согласие?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Отозвать"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "0"), object: row)], timeout: 5), .completed)
        XCTAssertEqual(app.switches["consent.terms"].firstMatch.value as? String, "1")
        (toggle.exists ? toggle : row).tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1"), object: row)], timeout: 5), .completed)
    }

    @MainActor
    func testSupportSheet() {
        let app = profile()
        app.buttons["profile.support"].tap()
        let close = app.buttons["support.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 8))
        _ = app.webViews.firstMatch.staticTexts["Начать диалог"].firstMatch.waitForExistence(timeout: 7)
        capture(app, "Техподдержка")
        close.tap()
        XCTAssertTrue(app.buttons["profile.support"].waitForExistence(timeout: 5))
    }
}
