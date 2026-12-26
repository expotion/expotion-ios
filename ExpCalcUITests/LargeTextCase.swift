import XCTest

/// Exercise the real screens with local test data. Overrides are scoped to this launch.
@MainActor
class LargeTextCase: XCTestCase {
    func launchLarge(_ fixtures: [String] = [], expert: Bool = false,
                     size: String = "UICTContentSizeCategoryAccessibilityXXXL") -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        let guest = fixtures.contains("-guestLoginFixture")
        app.launchArguments = [
            "-expcalc.proMode", expert ? "YES" : "NO",
            "-UIPreferredContentSizeCategoryName", size,
            "-expotionBoldTextFixture"
        ] + (guest ? [] : ["-expcalcSmokeTest"]) + fixtures
        app.launch()
        return app
    }

    /// Allow rows that are not instantiated yet (SwiftUI List or LazyVStack).
    func reveal(_ element: XCUIElement, in app: XCUIApplication,
                file: StaticString = #filePath, line: UInt = #line) {
        if !element.exists { _ = element.waitForExistence(timeout: 1) }
        for _ in 0..<12 {
            if element.exists && element.isHittable { break }
            let top = app.frame.minY
            let keyboard = app.keyboards.firstMatch
            let bottom = keyboard.exists ? keyboard.frame.minY : app.frame.maxY
            let height = max(120, bottom - top)
            let surface = app.coordinate(withNormalizedOffset: .zero)
            let start = surface.withOffset(CGVector(dx: app.frame.width * 0.51, dy: height * 0.77))
            let end = surface.withOffset(CGVector(dx: app.frame.width * 0.51, dy: height * 0.32))
            if element.exists && element.frame.midY < top + 90 {
                end.press(forDuration: 0.06, thenDragTo: start, withVelocity: .default, thenHoldForDuration: 0.1)
            } else {
                start.press(forDuration: 0.06, thenDragTo: end, withVelocity: .default, thenHoldForDuration: 0.1)
            }
        }
        XCTAssertTrue(element.isHittable || element.wait(for: \.isHittable, toEqual: true, timeout: 2), file: file, line: line)
        XCTAssertGreaterThanOrEqual(element.frame.minX, app.frame.minX - 1, file: file, line: line)
        XCTAssertLessThanOrEqual(element.frame.maxX, app.frame.maxX + 1, file: file, line: line)
    }

    func tap(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        reveal(element, in: app, file: file, line: line)
        element.tap()
    }

    func capture(_ app: XCUIApplication, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "AX-" + name
        shot.lifetime = .keepAlways
        add(shot)
        // Collect every clipped element in the visible viewport before exercising the next screen.
        let previous = continueAfterFailure
        continueAfterFailure = true
        defer { continueAfterFailure = previous }
        do {
            try app.performAccessibilityAudit(for: [.textClipped]) { issue in
                print("AX audit", name, issue.compactDescription, issue.element?.description ?? "no element", issue.detailedDescription)
                return false
            }
        } catch {
            XCTFail("Accessibility audit \(name): \(error)", file: file, line: line)
        }
    }
}
