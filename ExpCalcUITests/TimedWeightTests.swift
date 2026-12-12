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

        // A grouped row only identifies the latest measurement. The fixture may
        // contain a later sample, especially when testing shortly after midnight.
        let archive = app.buttons["weight.archive"]
        for _ in 0..<3 where !archive.isHittable { app.swipeUp() }
        archive.tap()
        let row = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "weight.measurement.timed-")
        ).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("71"))
        XCTAssertTrue(row.label.contains(":"))
        let close = app.buttons["weight.archive.close"]
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))

        let day = app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "Д", "День")).firstMatch
        for _ in 0..<3 where !day.isHittable { app.swipeDown() }
        XCTAssertTrue(day.isHittable)
        day.tap()
        let summary = app.descendants(matching: .any)["weight.daySummary"].firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(summary.label.contains("кг/ч"))
    }

    @MainActor
    func testEditMeasurementInCalendar() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-timedWeightSamples", "-expcalc.proMode", "YES"]
        app.launch()
        app.buttons["tracker.tab.dashboard"].tap()
        let archive = app.buttons["weight.archive"]
        for _ in 0..<3 where !archive.isHittable { app.swipeUp() }
        archive.tap()
        let close = app.buttons["weight.archive.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "weight.measurement."))
        let count = rows.count
        XCTAssertGreaterThan(count, 1)
        let row = rows.element(boundBy: 0)
        let id = row.identifier
        if !row.isHittable { app.swipeUp() }
        row.tap()
        let field = app.textFields["weight.kg"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["weight.openCalendar"].isEnabled)
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "73")
        let update = app.buttons["Обновить запись"]
        if !update.isHittable { app.swipeUp() }
        update.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        XCTAssertEqual(rows.count, count)
        XCTAssertTrue(app.buttons[id].label.contains("73"))
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        XCTAssertTrue(archive.waitForExistence(timeout: 5))
    }
}
