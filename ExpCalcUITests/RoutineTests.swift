import XCTest

final class RoutineTests: XCTestCase {
    @MainActor
    func testRecurringGoalCompletionBelongsToSelectedDay() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()
        let routine = app.buttons["tracker.tab.routine"]
        XCTAssertTrue(routine.waitForExistence(timeout: 8))
        routine.tap()

        let add = app.buttons["routine.add"]
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: add)
        waitForExpectations(timeout: 8)
        add.tap()
        let field = app.textFields["routine.title"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Daily walk")
        let oneTime = app.switches["routine.oneTime"]
        XCTAssertTrue(oneTime.exists)
        XCTAssertEqual(oneTime.value as? String, "0")
        field.typeText("\n")

        let goal = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "routine.item.")).firstMatch
        XCTAssertTrue(goal.waitForExistence(timeout: 8))
        XCTAssertEqual(goal.value as? String, "Не выполнено")
        goal.tap()
        expectation(for: NSPredicate(format: "value == %@", "Выполнено"), evaluatedWith: goal)
        waitForExpectations(timeout: 5)

        let progress = app.staticTexts["routine.progress.value"]
        expectation(for: NSPredicate(format: "label CONTAINS %@", "100"), evaluatedWith: progress)
        waitForExpectations(timeout: 5)

        app.buttons["Следующая неделя"].tap()
        expectation(for: NSPredicate(format: "value == %@", "Не выполнено"), evaluatedWith: goal)
        waitForExpectations(timeout: 8)
        app.buttons["Предыдущая неделя"].tap()
        expectation(for: NSPredicate(format: "value == %@", "Выполнено"), evaluatedWith: goal)
        waitForExpectations(timeout: 8)
    }

    @MainActor
    func testRoutineShowsMonthlyHistory() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES", "-expcalcRoutineSamples"]
        app.launch()
        app.buttons["tracker.tab.routine"].tap()

        let month = app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "Мес", "Месяц")).firstMatch
        XCTAssertTrue(month.waitForExistence(timeout: 8))
        if !month.isHittable { app.swipeUp() }
        month.tap()
        let chart = app.descendants(matching: .any)["routine.progress.chart"].firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 8))
        if !chart.isHittable { app.swipeUp() }
        let interval = app.staticTexts["routine.progress.period"]
        XCTAssertTrue(interval.exists)
        let recent = interval.label
        chart.swipeRight()
        expectation(for: NSPredicate(format: "label != %@", recent), evaluatedWith: interval)
        waitForExpectations(timeout: 5)

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Рутина за месяц"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
