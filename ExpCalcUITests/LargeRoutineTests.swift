import XCTest

@MainActor
final class LargeRoutineTests: LargeTextCase {
    private func routine(samples: Bool = false) -> XCUIApplication {
        let app = launchLarge(samples ? ["-expcalcRoutineSamples"] : [], expert: true)
        tap(app.buttons["tracker.tab.routine"], in: app)
        let add = app.buttons["routine.add"]
        XCTAssertTrue(add.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        return app
    }

    func testWeekSelectionAndMonthlyProgress() {
        let app = routine(samples: true)
        let days = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "routine.day."))
        reveal(days.firstMatch, in: app)
        XCTAssertEqual(days.count, 7)
        let week = days.allElementsBoundByIndex
        let selected = week.filter { $0.isSelected }
        XCTAssertEqual(selected.count, 1)
        guard let today = selected.first, let another = week.first(where: { !$0.isSelected }) else { return }
        capture(app, "RoutineWeek")
        tap(another, in: app)
        XCTAssertTrue(another.isSelected)
        XCTAssertFalse(today.isSelected)
        tap(today, in: app)
        XCTAssertTrue(today.isSelected)

        let period = app.buttons["routine.period"]
        reveal(period, in: app)
        let interval = app.staticTexts["routine.progress.period"]
        XCTAssertTrue(interval.waitForExistence(timeout: 5))
        let weekLabel = interval.label
        period.tap()
        let month = app.buttons["Месяц"].firstMatch
        XCTAssertTrue(month.waitForExistence(timeout: 4))
        month.tap()
        expectation(for: NSPredicate(format: "label != %@", weekLabel), evaluatedWith: interval)
        waitForExpectations(timeout: 5)
        reveal(app.descendants(matching: .any)["routine.progress.chart"].firstMatch, in: app)
        XCTAssertTrue(app.staticTexts["routine.progress.value"].label.contains("%"))
        capture(app, "RoutineMonthlyChart")
    }

    func testNewRoutineAndWeekdayTargets() {
        let app = routine()
        tap(app.buttons["routine.add"], in: app)
        let title = app.textFields["routine.title"]
        tap(title, in: app)
        title.typeText("Daily walk")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 4))
        capture(app, "RoutineNewGoal")
        let y = (keyboard.frame.minY - app.frame.minY - 28) / app.frame.height
        app.coordinate(withNormalizedOffset: .init(dx: 0.04, dy: y)).tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 4))

        let once = app.switches["routine.oneTime"].firstMatch
        reveal(once, in: app)
        XCTAssertEqual(once.value as? String, "0")
        let first = app.buttons["routine.weekday.1"]
        reveal(first, in: app)
        let weekdays = (1...7).map { app.buttons["routine.weekday.\($0)"] }
        var frames: [CGRect] = []
        for day in weekdays {
            XCTAssertTrue(day.isSelected)
            XCTAssertFalse(day.label.isEmpty)
            let frame = day.frame
            XCTAssertGreaterThanOrEqual(frame.width, 44)
            XCTAssertGreaterThanOrEqual(frame.height, 44)
            XCTAssertFalse(frames.contains { !$0.intersection(frame).isEmpty })
            frames.append(frame)
        }
        // Sunday = 1 for Calendar, Monday = 1 in the editor. Today's Calendar index is tomorrow's ISO index.
        let tomorrowISO = Calendar.current.component(.weekday, from: .now)
        let excluded = weekdays[tomorrowISO - 1]
        tap(excluded, in: app)
        XCTAssertFalse(excluded.isSelected)
        capture(app, "RoutineWeekdays")
        tap(app.buttons["routine.save"], in: app)
        XCTAssertTrue(title.waitForNonExistence(timeout: 6))
        let item = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "routine.item.")).firstMatch
        reveal(item, in: app)
        XCTAssertEqual(item.label, "Daily walk")
        item.tap()
        expectation(for: NSPredicate(format: "value == %@", "Выполнено"), evaluatedWith: item)
        waitForExpectations(timeout: 5)
        capture(app, "RoutineCompleted")
    }

    func testRenameFromChecklist() {
        let app = routine(samples: true)
        let item = app.buttons["routine.item.workout"]
        reveal(item, in: app)
        item.press(forDuration: 0.8)
        let rename = app.buttons["Переименовать"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        rename.tap()
        let title = app.textFields["routine.title"]
        reveal(title, in: app)
        XCTAssertEqual(title.value as? String, "Тренировка")
        XCTAssertFalse(app.switches["routine.oneTime"].exists)
        capture(app, "RoutineRename")
        title.coordinate(withNormalizedOffset: .init(dx: 0.97, dy: 0.5)).tap()
        title.typeText(" ABC\n")
        XCTAssertTrue(title.waitForNonExistence(timeout: 6))
        reveal(item, in: app)
        XCTAssertTrue(item.label.contains("ABC"))
        capture(app, "RoutineRenamed")
    }
}
