import XCTest

@MainActor
final class LargeWeightTests: LargeTextCase {
    func testDailyWeightChartAndMeasurementEditor() {
        let app = launchLarge(["-timedWeightSamples"], expert: true)
        tap(app.buttons["tracker.tab.dashboard"], in: app)
        let period = app.buttons["weight.period"]
        reveal(period, in: app)
        capture(app, "WeightMonth")
        period.tap()
        let day = app.buttons["День"].firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 4))
        day.tap()
        let summary = app.descendants(matching: .any)["weight.daySummary"].firstMatch
        reveal(summary, in: app)
        XCTAssertTrue(summary.label.contains("кг/ч"))
        capture(app, "WeightDay")

        tap(app.buttons["weight.archive"], in: app)
        let close = app.buttons["weight.archive.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        capture(app, "WeightArchive")
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "weight.measurement.")).firstMatch
        reveal(row, in: app)
        XCTAssertTrue(row.label.contains(":"))
        capture(app, "WeightMeasurements")
        row.tap()
        let field = app.textFields["weight.kg"]
        reveal(field, in: app)
        XCTAssertFalse(app.buttons["weight.openCalendar"].isEnabled)
        capture(app, "WeightEdit")
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "73")
        tap(app.buttons["Обновить запись"], in: app)
        XCTAssertTrue(field.waitForNonExistence(timeout: 6))
        XCTAssertTrue(row.label.contains("73"))
        tap(close, in: app)
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    }

    func testNewWeightAndTime() {
        let app = launchLarge(["-timedWeightSamples"], expert: true)
        tap(app.buttons["tracker.tab.dashboard"], in: app)
        tap(app.buttons["dashboard.addWeight"], in: app)
        let field = app.textFields["weight.kg"]
        tap(field, in: app)
        field.typeText("103")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        capture(app, "WeightInput")
        let time = app.descendants(matching: .any)["weight.time"].firstMatch
        reveal(time, in: app)
        capture(app, "WeightTime")
        tap(app.buttons["Сохранить"], in: app)
        XCTAssertTrue(field.waitForNonExistence(timeout: 6))
        tap(app.buttons["weight.archive"], in: app)
        let saved = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "weight.measurement.timed-")).firstMatch
        reveal(saved, in: app)
        XCTAssertTrue(saved.label.contains("103"))
    }

    func testWaterPresetsCustomVolumeAndGoal() {
        let app = launchLarge()
        let summary = app.buttons["water.summary"]
        reveal(summary, in: app)
        let initialValue = summary.value as? String
        capture(app, "WaterCard")
        tap(app.buttons["water.quick.250"], in: app)
        XCTAssertNotEqual(summary.value as? String, initialValue)
        tap(summary, in: app)
        let settings = app.buttons["water.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 6))
        capture(app, "WaterDetail")
        tap(app.buttons["Другой объём воды"], in: app)
        let field = app.textFields["water.amount"]
        tap(field, in: app)
        field.typeText("137")
        capture(app, "WaterInput")
        tap(app.buttons["water.save"], in: app)
        XCTAssertTrue(field.waitForNonExistence(timeout: 6))
        let entry = app.descendants(matching: .any)["water.entry.137"].firstMatch
        reveal(entry, in: app)
        capture(app, "WaterHistory")
        tap(settings, in: app)
        let goal = app.buttons["Цель по воде"]
        XCTAssertTrue(goal.waitForExistence(timeout: 4))
        goal.tap()
        reveal(field, in: app)
        capture(app, "WaterGoal")
        tap(app.buttons["Закрыть"], in: app)
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
    }
}
