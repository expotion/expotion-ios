import XCTest

@MainActor
final class LargeDiaryTests: LargeTextCase {
    func testCalendarAndDays() {
        let app = launchLarge()
        let today = app.staticTexts["diary.day"]
        XCTAssertTrue(today.waitForExistence(timeout: 10))
        let original = today.label
        let next = app.buttons["Следующий день"]
        XCTAssertFalse(next.isEnabled)
        capture(app, "Diary")
        tap(app.buttons["Предыдущий день"], in: app)
        XCTAssertTrue(next.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        XCTAssertNotEqual(today.label, original)
        capture(app, "Yesterday")
        tap(app.buttons["diary.calendar"], in: app)
        let close = app.buttons["Закрыть календарь"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        capture(app, "Calendar")
        tap(app.buttons["Сегодня"].firstMatch, in: app)
        XCTAssertTrue(close.waitForNonExistence(timeout: 4))
        XCTAssertTrue(today.wait(for: \.label, toEqual: original, timeout: 5))
        XCTAssertFalse(next.isEnabled)
    }

    func testMealSectionsAndUndo() {
        let app = launchLarge([], expert: true)
        XCTAssertTrue(app.buttons["diary.calorieGoal"].waitForExistence(timeout: 9))
        capture(app, "QuickDiary")
        let breakfast = app.buttons["meal.breakfast"]
        let meal = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Гречка", "150")).firstMatch
        reveal(breakfast, in: app)
        XCTAssertTrue(breakfast.label.contains("ккал"))
        capture(app, "Breakfast")
        breakfast.tap()
        XCTAssertTrue(meal.waitForNonExistence(timeout: 4))
        tap(breakfast, in: app)
        reveal(meal, in: app)
        XCTAssertTrue(meal.label.contains("Белки"))
        if meal.frame.midY > app.frame.height * 0.65 {
            app.coordinate(withNormalizedOffset: .init(dx: 0.55, dy: 0.58))
                .press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.55, dy: 0.27)), withVelocity: .slow, thenHoldForDuration: 0.2)
            reveal(meal, in: app)
        }
        capture(app, "DiaryMeal")
        meal.coordinate(withNormalizedOffset: .init(dx: 0.94, dy: 0.5))
            .press(forDuration: 0.06, thenDragTo: meal.coordinate(withNormalizedOffset: .init(dx: 0.01, dy: 0.5)))
        let undo = app.buttons["recordDeletion.undo"]
        // The system may leave a revealed action instead of completing the swipe on narrow screens.
        if !undo.waitForExistence(timeout: 1), app.buttons["Удалить"].exists {
            app.buttons["Удалить"].tap()
        }
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        XCTAssertTrue(undo.isHittable)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "AX-Undo"
        shot.lifetime = .keepAlways
        add(shot)
        undo.tap()
        XCTAssertTrue(meal.waitForExistence(timeout: 3))
        reveal(app.buttons["meal.add.snack"], in: app)
        capture(app, "DiaryBottom")
    }

    func testEnglishDiaryAndQuickSearch() {
        let app = launchLarge(["-AppleLanguages", "(en)", "-AppleLocale", "en_US"], expert: true)
        let breakfast = app.buttons["meal.breakfast"]
        XCTAssertTrue(breakfast.waitForExistence(timeout: 10))
        XCTAssertTrue(breakfast.label.contains("Breakfast"))
        capture(app, "EnglishDiary")
        reveal(breakfast, in: app)
        capture(app, "EnglishBreakfast")
        tap(app.buttons["tracker.search"], in: app)
        let field = app.textFields["foodSearch"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("grech 200")
        reveal(app.buttons["food.result.buckwheat"], in: app)
        capture(app, "EnglishSearch")
    }
}
