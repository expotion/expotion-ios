import XCTest

@MainActor
final class LargeSettingsTests: LargeTextCase {
    private func profile(verified: Bool = true) -> XCUIApplication {
        let app = launchLarge(verified ? ["-featureFixture", "-verifiedMemberFixture"] : ["-featureFixture"])
        let tab = app.tabBars.buttons["Профиль"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        let account = app.descendants(matching: .any)["profile.account"].firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 8))
        return app
    }

    private func features() -> XCUIApplication {
        let app = profile()
        tap(app.buttons["profile.proSettings"], in: app)
        XCTAssertTrue(app.buttons["membership.recheck"].waitForExistence(timeout: 5))
        return app
    }

    private func back(in app: XCUIApplication) {
        let button = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 5))
        button.tap()
    }

    func testAccountActionsAndMembership() {
        let app = profile(verified: false)
        let account = app.descendants(matching: .any)["profile.account"].firstMatch
        capture(app, "Profile")
        tap(account, in: app)
        let edit = app.buttons["account.nickname"]
        reveal(edit, in: app)
        capture(app, "Account")
        edit.tap()
        let nickname = app.textFields["account.nickname.input"]
        XCTAssertTrue(nickname.waitForExistence(timeout: 5))
        let save = app.buttons["account.nickname.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled)
        capture(app, "Nickname")
        tap(nickname, in: app)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        nickname.typeText("7")
        XCTAssertTrue(save.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        let cancel = app.buttons["account.nickname.cancel"]
        XCTAssertTrue(cancel.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertLessThanOrEqual(cancel.frame.maxY, app.keyboards.firstMatch.frame.minY)
        capture(app, "NicknameKeyboard")
        cancel.tap()
        XCTAssertTrue(nickname.waitForNonExistence(timeout: 5))

        let delete = app.buttons["profile.deleteAccount"]
        reveal(delete, in: app)
        capture(app, "AccountActions")
        delete.tap()
        let confirmation = app.alerts["Удалить аккаунт?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        let cancelDelete = confirmation.buttons["Отмена"]
        XCTAssertTrue(cancelDelete.wait(for: \.isHittable, toEqual: true, timeout: 5))
        cancelDelete.tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        back(in: app)
        XCTAssertTrue(account.waitForExistence(timeout: 5))
        reveal(app.buttons["membership.dismiss"], in: app)
        capture(app, "Membership")
        reveal(app.buttons["membership.join"], in: app)
        reveal(app.buttons["membership.verify"], in: app)
        capture(app, "MembershipActions")
    }

    func testSearchWeightAndWater() {
        let app = features()
        capture(app, "Features")
        tap(app.buttons["feature.search"], in: app)
        let quick = app.buttons["feature.search.quick"]
        let regular = app.buttons["feature.search.regular"]
        reveal(quick, in: app)
        capture(app, "SearchMenu")
        quick.tap()
        XCTAssertTrue(quick.wait(for: \.isSelected, toEqual: true, timeout: 5))
        tap(regular, in: app)
        XCTAssertTrue(regular.wait(for: \.isSelected, toEqual: true, timeout: 5))
        capture(app, "SearchRegular")
        back(in: app)

        tap(app.buttons["feature.weight"], in: app)
        let timed = app.switches["feature.timedWeight"].firstMatch
        reveal(timed, in: app)
        XCTAssertTrue(timed.isEnabled)
        capture(app, "WeightSettings")
        back(in: app)

        let water = app.switches["feature.water"].firstMatch
        reveal(water, in: app)
        XCTAssertTrue(water.label.contains("Вода"))
        XCTAssertEqual(water.value as? String, "1")
        let toggle = water.switches.firstMatch
        (toggle.exists ? toggle : water).tap()
        XCTAssertEqual(water.value as? String, "0")
        capture(app, "WaterDisabled")
        for id in ["routine", "voice", "barcode", "recipes", "products", "widgets"] {
            let item = app.switches["feature." + id].firstMatch
            reveal(item, in: app)
            XCTAssertFalse(item.label.isEmpty)
        }
        capture(app, "FeatureSwitches")
    }

    func testLiveActivityAndLockScreen() {
        let app = features()
        tap(app.buttons["profile.activitySettings"], in: app)
        reveal(app.switches["profile.nutritionActivity"].firstMatch, in: app)
        capture(app, "Activity")
        tap(app.buttons["activity.layout"], in: app)
        XCTAssertTrue(app.staticTexts["Содержимое эфира"].firstMatch.waitForExistence(timeout: 5))
        capture(app, "ActivityLayout")
        back(in: app)
        tap(app.buttons["activity.widgets"], in: app)
        XCTAssertTrue(app.staticTexts["Виджеты"].firstMatch.waitForExistence(timeout: 5))
        capture(app, "LockScreenWidgets")
    }

    func testStorageAndDocuments() {
        let app = profile()
        tap(app.buttons["profile.cache"], in: app)
        let limit = app.descendants(matching: .any)["cache.limit"].firstMatch
        reveal(limit, in: app)
        XCTAssertTrue(limit.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        capture(app, "CacheLimit")
        reveal(app.descendants(matching: .any)["cache.pending"].firstMatch, in: app)
        capture(app, "CacheSync")
        back(in: app)

        tap(app.buttons["profile.consents"], in: app)
        for id in ["terms", "privacy", "consent"] {
            let link = app.descendants(matching: .any)["document." + id].firstMatch
            reveal(link, in: app)
            XCTAssertFalse(link.label.isEmpty)
        }
        capture(app, "Documents")
        for id in ["terms", "personalData", "ai", "training"] {
            let item = app.switches["consent." + id].firstMatch
            reveal(item, in: app)
            XCTAssertFalse(item.label.isEmpty)
            if id == "personalData" { capture(app, "Consents") }
        }
        capture(app, "TrainingConsent")
        reveal(app.switches["Аналитика приложения"].firstMatch, in: app)
        capture(app, "AnalyticsConsent")
    }
}
