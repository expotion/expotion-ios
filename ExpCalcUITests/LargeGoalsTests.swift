import XCTest

@MainActor
final class LargeGoalsTests: LargeTextCase {
    private func fill(_ name: String, _ text: String, in app: XCUIApplication) {
        let field = app.textFields["goals." + name]
        reveal(field, in: app)
        let previous = field.value as? String ?? ""
        field.coordinate(withNormalizedOffset: .init(dx: 0.97, dy: 0.5)).tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        if !previous.isEmpty && previous != field.placeholderValue {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count))
        }
        field.typeText(text)
        XCTAssertEqual(field.value as? String, text)
        let y = (keyboard.frame.minY - app.frame.minY - 28) / app.frame.height
        app.coordinate(withNormalizedOffset: .init(dx: 0.015, dy: y)).tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3))
    }

    func testWelcomeAndCalculation() {
        let app = launchLarge(["-expcalcGoalSetupTest"])
        let lose = app.buttons["goals.mode.lose"]
        XCTAssertTrue(lose.waitForExistence(timeout: 10))
        capture(app, "GoalWelcome")
        tap(lose, in: app)
        XCTAssertTrue(lose.isSelected)
        let calculate = app.buttons["goals.calculate"]
        reveal(calculate, in: app)
        capture(app, "GoalChoices")
        calculate.tap()
        let sex = app.buttons["goals.sex.male"]
        tap(sex, in: app)
        capture(app, "Parameters")
        fill("height", "183", in: app)
        fill("age", "29", in: app)
        fill("weight", "107", in: app)
        let known = app.switches["goals.knowsMaintenance"].firstMatch
        reveal(known, in: app)
        capture(app, "Maintenance")
        tap(app.buttons["goals.next"], in: app)
        let calories = app.textFields["goals.calories"]
        reveal(calories, in: app)
        XCTAssertEqual(calories.value as? String, "2192")
        capture(app, "GoalCalories")
        reveal(app.textFields["goals.carbs"], in: app)
        capture(app, "GoalMacros")
        let pace = app.sliders["goals.speed"]
        reveal(pace, in: app)
        XCTAssertFalse(pace.label.isEmpty)
        pace.adjust(toNormalizedSliderPosition: 0.23)
        capture(app, "Pace")
        tap(app.buttons["goals.save"], in: app)
        XCTAssertTrue(app.buttons["diary.calorieGoal"].waitForExistence(timeout: 8))
    }

    func testManualEntry() {
        let app = launchLarge(["-expcalcGoalSetupTest"])
        let manual = app.buttons["goals.manual"]
        XCTAssertTrue(manual.waitForExistence(timeout: 10))
        tap(manual, in: app)
        tap(app.buttons["goals.mode.maintain"], in: app)
        fill("calories", "2100", in: app)
        reveal(app.textFields["goals.protein"], in: app)
        capture(app, "ManualMacros")
        let save = app.buttons["goals.save"]
        reveal(save, in: app)
        XCTAssertTrue(save.isEnabled)
        capture(app, "ManualActions")
        save.tap()
        XCTAssertTrue(app.buttons["diary.calorieGoal"].waitForExistence(timeout: 8))
    }
}
