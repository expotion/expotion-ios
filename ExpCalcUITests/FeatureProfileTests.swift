import XCTest

extension XCUIApplication {
    @MainActor
    func openSettingsRow(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = buttons[identifier].firstMatch
        // The membership card can push subsequent sections below the fold.
        if !row.waitForExistence(timeout: 2) || !row.isHittable { swipeUp() }
        XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 5), file: file, line: line)
        row.tap()
    }
}

final class FeatureProfileTests: XCTestCase {
    @MainActor
    private func profile(expired: Bool = false, verified: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "NO", "-featureFixture"]
        if verified { app.launchArguments.append("-verifiedMemberFixture") }
        if expired { app.launchArguments.append("-expiredFeatureFixture") }
        app.launch()
        let tab = app.tabBars.buttons["Профиль"]
        XCTAssertTrue(tab.waitForExistence(timeout: 8))
        tab.tap()
        XCTAssertTrue(app.descendants(matching: .any)["profile.account"].waitForExistence(timeout: 8))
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
        let save = alert.buttons["Сохранить"]
        XCTAssertTrue(save.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        save.tap()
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
    func testMembershipDismissalOnlyHidesProfileCard() {
        let app = profile()
        let dismiss = app.buttons["membership.dismiss"]
        let verify = app.buttons["membership.verify"]
        XCTAssertTrue(dismiss.waitForExistence(timeout: 5))
        XCTAssertTrue(verify.exists)
        XCTAssertFalse(app.buttons["profile.activitySettings"].exists)
        capture(app, "Профиль с карточкой доступа")
        dismiss.tap()
        XCTAssertTrue(verify.waitForNonExistence(timeout: 5))
        capture(app, "Профиль после закрытия карточки")

        app.openSettingsRow("profile.proSettings")
        XCTAssertTrue(verify.waitForExistence(timeout: 5))
        XCTAssertFalse(dismiss.exists)
        capture(app, "Функции с карточкой доступа")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["profile.account"].waitForExistence(timeout: 5))
        XCTAssertFalse(verify.exists)
        app.tabBars.buttons["Дневник"].tap()
        app.tabBars.buttons["Профиль"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["profile.account"].waitForExistence(timeout: 5))
        XCTAssertFalse(dismiss.exists)
        XCTAssertFalse(verify.exists)
    }

    @MainActor
    func testVerifiedMemberHasNoLoginSetting() {
        let app = profile(verified: true)
        app.openSettingsRow("profile.proSettings")
        XCTAssertTrue(app.buttons["feature.search"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["membership.recheck"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["membership.enableLogin"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["membership.loginEnabled"].exists)
        XCTAssertFalse(app.buttons["membership.verify"].exists)
    }

    @MainActor
    func testTelegramGuestReturn() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-guestLoginFixture", "-guestLoginSuite", UUID().uuidString,
                               "-expcalc.proMode", "YES"]
        app.launch()
        let tab = app.buttons["tracker.tab.profile"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        let login = app.buttons["profile.login"]
        XCTAssertTrue(login.waitForExistence(timeout: 5))
        let code = String(repeating: "A", count: 43)
        app.open(try XCTUnwrap(URL(string: "expotion-dev://telegram-login?code=" + code)))
        XCTAssertTrue(login.waitForNonExistence(timeout: 8))
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        XCTAssertTrue(app.descendants(matching: .any)["profile.account"].waitForExistence(timeout: 8))
        XCTAssertFalse(login.exists)
    }

    @MainActor
    func testLocalTrialWithoutProfile() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-guestLoginFixture", "-guestLoginSuite", UUID().uuidString,
                               "-expcalc.proMode", "YES", "-missingProfileFixture"]
        app.launch()
        let tab = app.buttons["tracker.tab.profile"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        XCTAssertTrue(app.buttons["profile.login"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["membership.verify"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["30"].exists || app.otherElements["Осталось дней"].exists)
        capture(app, "Локальный отсчёт")
        app.swipeUp()
        XCTAssertFalse(app.buttons["profile.guestAccount"].exists)
        XCTAssertFalse(app.staticTexts["Профиль гостя"].exists)
    }

    @MainActor
    func testWeightAndVoiceCanBeDisabledIndependently() {
        let app = profile()
        XCTAssertTrue(app.tabBars.buttons["Дашборд"].exists)
        app.openSettingsRow("profile.proSettings")
        XCTAssertTrue(app.buttons["feature.search"].waitForExistence(timeout: 5))
        capture(app, "Функции")
        app.openSettingsRow("feature.weight")
        func flip(_ id: String) {
            let row = app.switches[id].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            if !row.isHittable { app.swipeUp() }
            let value = row.value as? String
            let toggle = row.switches.firstMatch
            (toggle.exists ? toggle : row).tap()
            XCTAssertEqual(row.value as? String, value == "1" ? "0" : "1")
        }
        flip("feature.timedWeight")
        capture(app, "Замеры по часам")
        flip("feature.weight")
        XCTAssertFalse(app.switches["feature.timedWeight"].firstMatch.isEnabled)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["feature.weight"].waitForExistence(timeout: 5))
        app.swipeUp()
        for id in ["routine", "voice", "barcode", "recipes", "products", "widgets"] {
            XCTAssertTrue(app.switches["feature." + id].firstMatch.waitForExistence(timeout: 5))
        }
        flip("feature.voice")
        flip("feature.widgets")
        capture(app, "Переключатели")
        flip("feature.widgets")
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
        app.openSettingsRow("profile.proSettings")
        XCTAssertTrue(app.buttons["membership.verify"].waitForExistence(timeout: 5))
        capture(app, "Базовый доступ")
        app.openSettingsRow("feature.search")
        let quick = app.buttons["feature.search.quick"]
        XCTAssertTrue(quick.waitForExistence(timeout: 5))
        XCTAssertFalse(quick.isEnabled)
        XCTAssertTrue(app.buttons["feature.search.regular"].isSelected)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["feature.search"].waitForExistence(timeout: 5))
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
        let app = profile(verified: true)
        capture(app, "Строки профиля")
        app.openSettingsRow("profile.consents")
        for key in ["terms", "privacy", "consent"] {
            XCTAssertTrue(app.descendants(matching: .any)["document." + key].firstMatch.waitForExistence(timeout: 5))
        }
        let row = app.switches["consent.personalData"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["Аналитика приложения"].firstMatch.exists)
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
        app.openSettingsRow("profile.support")
        let close = app.buttons["support.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 8))
        _ = app.webViews.firstMatch.staticTexts["Начать диалог"].firstMatch.waitForExistence(timeout: 7)
        capture(app, "Техподдержка")
        close.tap()
        XCTAssertTrue(app.buttons["profile.support"].waitForExistence(timeout: 5))
    }
}
