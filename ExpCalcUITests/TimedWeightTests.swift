import XCTest

final class TimedWeightTests: XCTestCase {
    @MainActor
    func testExpertRecordsTimedWeightOnDayChart() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-timedWeightSamples", "-expcalc.proMode", "YES"]
        app.launch()
        app.buttons["tracker.tab.dashboard"].tap()
        let addWeight = app.buttons["dashboard.addWeight"]
        XCTAssertTrue(addWeight.waitForExistence(timeout: 8))
        addWeight.tap()

        let timePicker = app.descendants(matching: .any)["weight.time"].firstMatch
        XCTAssertTrue(timePicker.waitForExistence(timeout: 5))
        let field = app.textFields["weight.kg"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("71")
        let save = app.buttons["Сохранить"]
        if !save.isHittable { app.swipeUp() }
        save.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))

        let row = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "weight.history.timed-")).firstMatch
        for _ in 0..<3 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("71"))
        XCTAssertTrue(row.label.contains(":"))

        let day = app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "Д", "День")).firstMatch
        for _ in 0..<3 where !day.isHittable { app.swipeDown() }
        XCTAssertTrue(day.isHittable)
        day.tap()
        let summary = app.descendants(matching: .any)["weight.daySummary"].firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(summary.label.contains("кг/ч"))
    }
}
