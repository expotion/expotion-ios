import XCTest

final class GuestLoginTests: XCTestCase {
    @MainActor
    private func openGuestLogin() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-guestLoginFixture", "-expcalc.proMode", "YES"]
        app.launch()

        let profile = app.buttons["tracker.tab.profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 8))
        profile.tap()

        let login = app.buttons["profile.login"]
        let account = app.descendants(matching: .any)["profile.account"]
        XCTAssertTrue(login.waitForExistence(timeout: 8))
        XCTAssertFalse(account.exists)
        login.tap()

        XCTAssertTrue(app.textFields["login.email"].waitForExistence(timeout: 8))
        return app
    }

    @MainActor
    private func requestCode(_ address: String, in app: XCUIApplication) {
        let email = app.textFields["login.email"]
        XCTAssertTrue(email.waitForExistence(timeout: 8))
        email.tap()
        email.typeText(address)
        let submit = app.buttons["login.submit"]
        let agreement = app.switches["login.agree"].firstMatch
        XCTAssertTrue(agreement.waitForExistence(timeout: 5))
        XCTAssertTrue(submit.exists)
        XCTAssertFalse(submit.isEnabled)
        let control = agreement.switches.firstMatch
        (control.exists ? control : agreement).tap()
        XCTAssertTrue(submit.isEnabled)
        submit.tap()
        XCTAssertTrue(app.textFields["login.code"].waitForExistence(timeout: 8))
    }

    @MainActor
    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testGmailShortcutAndChangeAddress() {
        let app = openGuestLogin()
        capture(app, name: "Вход по почте")
        let address = "expotion.fixture@gmail.com"
        requestCode(address, in: app)
        let gmail = app.buttons["login.gmail"]
        XCTAssertTrue(gmail.waitForExistence(timeout: 5))
        capture(app, name: "Подтверждение кода Gmail")
        app.buttons["login.change"].tap()
        let email = app.textFields["login.email"]
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        XCTAssertEqual(email.value as? String, address)
        XCTAssertFalse(gmail.exists)
        XCTAssertFalse(app.textFields["login.code"].exists)
    }

    @MainActor
    func testGuestCanCancelThenSignInWithLeadingZeroCode() {
        let app = openGuestLogin()
        let profile = app.buttons["tracker.tab.profile"]
        let login = app.buttons["profile.login"]
        let account = app.descendants(matching: .any)["profile.account"]
        let email = app.textFields["login.email"]
        app.buttons["login.cancel"].tap()
        XCTAssertTrue(email.waitForNonExistence(timeout: 5))
        XCTAssertTrue(login.waitForExistence(timeout: 5))
        XCTAssertFalse(account.exists)
        login.tap()

        requestCode("qa@example.invalid", in: app)
        XCTAssertFalse(app.buttons["login.gmail"].exists)

        let code = app.textFields["login.code"]
        let resend = app.buttons["login.resend"]
        XCTAssertTrue(resend.waitForExistence(timeout: 5))
        XCTAssertFalse(resend.isEnabled)
        code.tap()
        code.typeText("01234")
        XCTAssertTrue(code.exists)
        code.typeText("5")
        XCTAssertTrue(code.waitForNonExistence(timeout: 8))
        profile.tap()

        XCTAssertTrue(account.waitForExistence(timeout: 8))
        XCTAssertFalse(login.exists)
        XCTAssertFalse(code.exists)

        account.tap()
        let logout = app.buttons["account.logout"]
        XCTAssertTrue(logout.waitForExistence(timeout: 5))
        logout.tap()
        XCTAssertTrue(logout.waitForNonExistence(timeout: 5))
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        profile.tap()
        XCTAssertTrue(login.waitForExistence(timeout: 5))
        XCTAssertFalse(account.exists)
        XCTAssertFalse(app.buttons["profile.logout"].exists)
    }
}
