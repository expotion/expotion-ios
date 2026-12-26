import XCTest

#if DEBUG
@MainActor
final class LargeSessionTests: LargeTextCase {
    func testFirstLaunchWithoutNetworkOpensLocalDiary() {
        let app = launchLarge(["-guestLoginFixture", "-guestLoginSuite", UUID().uuidString, "-offlineDiaryFixture"], expert: true)
        let offline = app.buttons["connection.offline"].firstMatch
        XCTAssertTrue(offline.waitForExistence(timeout: 12))
        tap(offline, in: app)
        XCTAssertTrue(offline.waitForNonExistence(timeout: 5))
        reveal(app.buttons["diary.calorieGoal"], in: app)
        capture(app, "FirstOfflineDiary")
    }

    func testGuestCanReadConsentsAndEnterCode() {
        let app = launchLarge(["-guestLoginFixture", "-guestLoginSuite", UUID().uuidString], expert: true)
        let profile = app.buttons["tracker.tab.profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 10))
        tap(profile, in: app)
        let login = app.buttons["profile.login"]
        reveal(login, in: app)
        capture(app, "GuestProfile")
        login.tap()

        let email = app.textFields["login.email"]
        tap(email, in: app)
        XCTAssertFalse(email.label.isEmpty)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        capture(app, "EmailKeyboard")
        email.typeText("consent@example.invalid")

        let submit = app.buttons["login.submit"]
        for id in ["terms", "personalData"] {
            let agreement = app.switches["login." + id].firstMatch
            XCTAssertTrue(agreement.waitForExistence(timeout: 8))
            reveal(agreement, in: app)
            XCTAssertFalse(agreement.label.isEmpty)
            XCTAssertFalse(submit.isEnabled)
            capture(app, "Login-" + id)
            let control = agreement.switches.firstMatch
            (control.exists ? control : agreement).tap()
        }
        XCTAssertTrue(submit.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        tap(submit, in: app)

        let code = app.textFields["login.code"]
        XCTAssertTrue(code.waitForExistence(timeout: 8))
        XCTAssertFalse(code.label.isEmpty)
        reveal(app.buttons["login.change"], in: app)
        capture(app, "CodeDestination")
        tap(code, in: app)
        code.typeText("01234")
        XCTAssertEqual(code.value as? String, "01234")
        XCTAssertTrue(app.buttons["login.cancel"].isHittable)
        capture(app, "CodeKeyboard")
        code.typeText("5")
        XCTAssertTrue(code.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.buttons["diary.calorieGoal"].waitForExistence(timeout: 8))
        tap(profile, in: app)
        XCTAssertTrue(app.descendants(matching: .any)["profile.account"].firstMatch.waitForExistence(timeout: 6))
        XCTAssertFalse(login.exists)
    }

    func testStartupNoticeLeavesRoomForCloseAndReturnsToDiary() {
        let app = launchLarge(["-startupNoticeFixture"])
        let close = app.buttons["startup.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        reveal(close, in: app)
        XCTAssertFalse(close.label.isEmpty)
        XCTAssertGreaterThanOrEqual(close.frame.height, 44)
        XCTAssertGreaterThanOrEqual(close.frame.width, 44)
        XCTAssertTrue(app.webViews.staticTexts["Дневник доступен."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Script ran"].exists)
        capture(app, "StartupNotice")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 4))
        reveal(app.buttons["diary.calorieGoal"], in: app)
    }

    func testConnectionHelpScrollsWithOfflineActionInReach() {
        let app = launchLarge(["-offlineDiaryFixture"], expert: true)
        let offline = app.buttons["connection.offline"].firstMatch
        XCTAssertTrue(offline.waitForExistence(timeout: 12))
        XCTAssertTrue(offline.isHittable)
        XCTAssertFalse(offline.label.isEmpty)
        capture(app, "Connection")
        let help = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Попробуйте отключить VPN")).firstMatch
        reveal(help, in: app)
        XCTAssertLessThan(help.frame.minY, offline.frame.minY)
        XCTAssertTrue(offline.isHittable)
        capture(app, "ConnectionHelp")
        tap(offline, in: app)
        XCTAssertTrue(offline.waitForNonExistence(timeout: 5))
    }
}
#endif
