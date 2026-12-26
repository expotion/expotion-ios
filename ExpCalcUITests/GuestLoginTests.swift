import XCTest
import UIKit

final class GuestLoginTests: XCTestCase {
    @MainActor
    func testHealthyProbeWaitsForGuestDiaryBeforeShowingSuccess() {
        checkRecovery("-recoverGuestFixture")
    }

    @MainActor
    func testHealthySessionCannotDismissOutageWhileDiaryReadsFail() {
        checkRecovery("-recoverEntriesFixture")
    }

    @MainActor
    func testBriefOutageKeepsBothConnectionMessagesHidden() {
        let app = XCUIApplication()
        app.launchArguments = ["-guestLoginFixture", "-recoverGuestFixture", "-briefOutage",
                               "-guestLoginSuite", UUID().uuidString]
        app.launch()
        let alerts = [app.buttons["connection.offline"], app.staticTexts["Подключение восстановлено"],
                      app.staticTexts["Не удалось открыть дневник. Попробуйте ещё раз."]]
        let unexpected = alerts.map { element in
            let check = expectation(for: NSPredicate(format: "exists == true"), evaluatedWith: element)
            check.isInverted = true
            return check
        }
        wait(for: unexpected, timeout: 7)
        XCTAssertTrue(app.buttons["diary.calorieGoal"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func checkRecovery(_ fixture: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-guestLoginFixture", fixture, "-guestLoginSuite", UUID().uuidString]
        app.launch()
        let offline = app.buttons["connection.offline"]
        XCTAssertFalse(offline.waitForExistence(timeout: 3))
        XCTAssertTrue(offline.waitForExistence(timeout: 8))
        let premature = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: offline)
        premature.isInverted = true
        wait(for: [premature], timeout: 6)
        XCTAssertTrue(offline.waitForNonExistence(timeout: 25))
        XCTAssertTrue(app.buttons["diary.calorieGoal"].waitForExistence(timeout: 8))
        XCTAssertFalse(offline.exists)
    }

    @MainActor
    private func launchGuest(suite: UUID? = nil) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-guestLoginFixture", "-expcalc.proMode", "YES"]
        if let suite {
            app.launchArguments += ["-guestLoginSuite", suite.uuidString]
        }
        app.launch()
        return app
    }

    @MainActor
    private func openGuestLogin(suite: UUID? = nil, dismissTip: Bool = false) -> XCUIApplication {
        let app = launchGuest(suite: suite)
        if dismissTip {
            let tip = app.buttons["diary.guestLogin"]
            XCTAssertTrue(tip.waitForExistence(timeout: 8))
            app.buttons["diary.dismissGuestTip"].tap()
            XCTAssertTrue(tip.waitForNonExistence(timeout: 5))
        }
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
        XCTAssertTrue(submit.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        XCTAssertFalse(app.switches["login.terms"].firstMatch.exists)
        XCTAssertFalse(app.switches["login.personalData"].firstMatch.exists)
        submit.tap()
        XCTAssertTrue(app.textFields["login.code"].waitForExistence(timeout: 8))
    }

    @MainActor
    private func toggle(_ agreement: XCUIElement) {
        let control = agreement.switches.firstMatch
        (control.exists ? control : agreement).tap()
    }

    @MainActor
    func testSheetBackgroundDismissesKeyboardAndKeepsInput() {
        let app = openGuestLogin(suite: UUID())
        let email = app.textFields["login.email"]
        let keyboard = app.keyboards.firstMatch
        email.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        email.typeText("demo")
        email.tap()
        XCTAssertTrue(keyboard.exists)

        // Empty space between the login subtitle and the email field.
        email.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
            .withOffset(CGVector(dx: 0, dy: -24)).tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 4))
        XCTAssertEqual(email.value as? String, "demo")
        email.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 4))
        app.buttons["login.cancel"].tap()
        XCTAssertTrue(email.waitForNonExistence(timeout: 4))
    }

    @MainActor
    func testOnlyMissingPersonalDataConsentIsShown() {
        let app = openGuestLogin(suite: UUID())
        let email = app.textFields["login.email"]
        email.tap()
        email.typeText("partial@example.invalid")
        let privacy = app.switches["login.personalData"].firstMatch
        XCTAssertTrue(privacy.waitForExistence(timeout: 8))
        XCTAssertFalse(app.switches["login.terms"].firstMatch.exists)
        let submit = app.buttons["login.submit"]
        XCTAssertFalse(submit.isEnabled)
        toggle(privacy)
        XCTAssertTrue(submit.wait(for: \.isEnabled, toEqual: true, timeout: 8))

        // Changing the address must discard checks made for another account.
        email.tap()
        email.typeText("x")
        XCTAssertTrue(privacy.waitForNonExistence(timeout: 8))
        XCTAssertTrue(submit.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        email.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertTrue(privacy.waitForExistence(timeout: 8))
        XCTAssertFalse(submit.isEnabled)
        toggle(privacy)
        XCTAssertTrue(submit.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        submit.tap()
        let code = app.textFields["login.code"]
        XCTAssertTrue(code.waitForExistence(timeout: 8))
        XCTAssertFalse(privacy.exists)
        code.tap()
        code.typeText("012345")
        XCTAssertTrue(app.buttons["diary.calorieGoal"].waitForExistence(timeout: 8))
    }

    @MainActor
    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testGuestTipOpensLoginAndStaysDismissedAfterRelaunch() {
        let app = launchGuest(suite: UUID())
        let tip = app.buttons["diary.guestLogin"]
        let close = app.buttons["diary.dismissGuestTip"]
        let email = app.textFields["login.email"]
        XCTAssertTrue(tip.waitForExistence(timeout: 8))
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["diary.calorieGoal"].waitForExistence(timeout: 8))
        capture(app, name: "Подсказка о синхронизации в дневнике")
        tip.tap()
        XCTAssertTrue(email.waitForExistence(timeout: 8))
        let cancel = app.buttons["login.cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(cancel.frame.minY, app.frame.height * 0.1)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "CompactLogin"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["login.cancel"].tap()
        XCTAssertTrue(email.waitForNonExistence(timeout: 5))
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(tip.waitForNonExistence(timeout: 5))
        XCTAssertFalse(close.exists)
        XCTAssertFalse(email.exists)

        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["diary.calorieGoal"].waitForExistence(timeout: 8))
        XCTAssertFalse(tip.waitForExistence(timeout: 2))
        XCTAssertFalse(close.exists)
        app.buttons["tracker.tab.profile"].tap()
        XCTAssertTrue(app.buttons["profile.login"].waitForExistence(timeout: 5))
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

    #if DEBUG && targetEnvironment(simulator)
    @MainActor
    func testPendingCodeSurvivesRelaunchUntilCancelled() {
        let app = openGuestLogin(suite: UUID())
        requestCode("relaunch@example.invalid", in: app)
        app.terminate()
        app.launch()

        let code = app.textFields["login.code"]
        XCTAssertTrue(code.waitForExistence(timeout: 8))
        let resend = app.buttons["login.resend"]
        XCTAssertTrue(resend.waitForExistence(timeout: 5))
        XCTAssertFalse(resend.isEnabled)
        app.buttons["login.cancel"].tap()
        XCTAssertTrue(code.waitForNonExistence(timeout: 5))

        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["tracker.tab.profile"].waitForExistence(timeout: 8))
        XCTAssertFalse(code.waitForExistence(timeout: 2))
        XCTAssertFalse(app.textFields["login.email"].exists)
        XCTAssertFalse(app.buttons["login.cancel"].exists)
    }

    @MainActor
    func testReturnWithCopiedCodeHandlesPasteOrSystemDenial() {
        let app = openGuestLogin()
        requestCode("paste@example.invalid", in: app)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5)
                      || app.state == .runningBackgroundSuspended)

        UIPasteboard.general.setItems(
            [["public.utf8-plain-text": "012345"]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)]
        )
        app.activate()

        // iOS can remember a previous decision and skip the system prompt.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allowPaste = NSPredicate(format: "label IN %@", ["Allow Paste", "Разрешить вставку"])
        for host in [springboard, app] {
            let allow = host.alerts.buttons.matching(allowPaste).firstMatch
            if allow.waitForExistence(timeout: 3) {
                allow.tap()
                break
            }
        }

        XCTAssertEqual(app.state, .runningForeground)
        if app.staticTexts["login.pasteUnavailable"].exists {
            // The simulator can deny cross-app paste without displaying a prompt.
            capture(app, name: "Отказ iOS — доступен ручной ввод")
            let field = app.textFields["login.code"]
            field.tap()
            field.typeText("012345")
        }
        XCTAssertTrue(app.textFields["login.code"].waitForNonExistence(timeout: 8))
        app.buttons["tracker.tab.profile"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["profile.account"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["profile.login"].exists)
    }
    #endif

    @MainActor
    func testGuestCanCancelThenSignInWithLeadingZeroCode() {
        let app = openGuestLogin(dismissTip: true)
        let profile = app.buttons["tracker.tab.profile"]
        let login = app.buttons["profile.login"]
        let account = app.descendants(matching: .any)["profile.account"]
        let email = app.textFields["login.email"]
        app.buttons["login.cancel"].tap()
        XCTAssertTrue(email.waitForNonExistence(timeout: 5))
        XCTAssertTrue(login.waitForExistence(timeout: 5))
        XCTAssertFalse(account.exists)
        login.tap()

        XCTAssertTrue(email.waitForExistence(timeout: 8))
        email.tap()
        email.typeText("consent@example.invalid")
        let terms = app.switches["login.terms"].firstMatch
        let privacy = app.switches["login.personalData"].firstMatch
        XCTAssertTrue(terms.waitForExistence(timeout: 8))
        XCTAssertTrue(privacy.waitForExistence(timeout: 8))
        XCTAssertLessThan(terms.frame.midY, privacy.frame.midY)
        let submit = app.buttons["login.submit"]
        XCTAssertTrue(submit.exists)
        XCTAssertFalse(submit.isEnabled)
        capture(app, name: "Два согласия перед отправкой кода")
        toggle(terms)
        XCTAssertFalse(submit.isEnabled)
        toggle(privacy)
        XCTAssertTrue(submit.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        toggle(terms)
        XCTAssertFalse(submit.isEnabled)
        toggle(terms)
        XCTAssertTrue(submit.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        submit.tap()
        XCTAssertTrue(app.textFields["login.code"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["login.gmail"].exists)

        let code = app.textFields["login.code"]
        let resend = app.buttons["login.resend"]
        XCTAssertTrue(resend.waitForExistence(timeout: 5))
        XCTAssertFalse(resend.isEnabled)
        code.tap()
        code.typeText("01234")
        XCTAssertTrue(code.exists)
        XCTAssertFalse(app.switches["login.terms"].firstMatch.exists)
        XCTAssertFalse(app.switches["login.personalData"].firstMatch.exists)
        code.typeText("5")
        XCTAssertTrue(code.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.buttons["diary.calorieGoal"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["diary.guestLogin"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["diary.dismissGuestTip"].exists)
        profile.tap()

        XCTAssertTrue(account.waitForExistence(timeout: 8))
        XCTAssertFalse(login.exists)
        XCTAssertFalse(code.exists)

        account.tap()
        let logout = app.buttons["account.logout"]
        XCTAssertTrue(logout.waitForExistence(timeout: 5))
        logout.tap()
        XCTAssertTrue(logout.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["diary.guestLogin"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["diary.dismissGuestTip"].exists)
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        profile.tap()
        XCTAssertTrue(login.waitForExistence(timeout: 5))
        XCTAssertFalse(account.exists)
        XCTAssertFalse(app.buttons["profile.logout"].exists)
    }
}
