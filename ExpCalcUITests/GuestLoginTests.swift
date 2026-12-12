import XCTest

final class GuestLoginTests: XCTestCase {
    @MainActor
    func testGuestCanCancelThenSignInWithLeadingZeroCode() {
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

        let email = app.textFields["login.email"]
        XCTAssertTrue(email.waitForExistence(timeout: 8))
        app.buttons["login.cancel"].tap()
        XCTAssertTrue(email.waitForNonExistence(timeout: 5))
        XCTAssertTrue(login.waitForExistence(timeout: 5))
        XCTAssertFalse(account.exists)
        login.tap()

        XCTAssertTrue(email.waitForExistence(timeout: 8))
        email.tap()
        email.typeText("qa@example.invalid")
        app.buttons["login.submit"].tap()

        let code = app.textFields["login.code"]
        XCTAssertTrue(code.waitForExistence(timeout: 8))
        let resend = app.buttons["login.resend"]
        XCTAssertTrue(resend.waitForExistence(timeout: 5))
        XCTAssertFalse(resend.isEnabled)
        let verify = app.buttons["login.verify"]
        XCTAssertFalse(verify.isEnabled)
        code.tap()
        code.typeText("012345")
        XCTAssertTrue(verify.isEnabled)
        verify.tap()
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
