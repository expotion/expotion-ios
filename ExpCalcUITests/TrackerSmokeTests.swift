import XCTest

final class TrackerSmokeTests: XCTestCase {
    @MainActor
    func testPhoneDiaryStaysPortrait() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let device = XCUIDevice.shared
        let initial = device.orientation
        defer { device.orientation = initial.isValidInterfaceOrientation ? initial : .portrait }
        device.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest"]
        app.launch()
        let date = app.staticTexts["diary.day"]
        XCTAssertTrue(date.waitForExistence(timeout: 10))
        let portrait = app.windows.firstMatch.frame.size
        XCTAssertLessThan(portrait.width, portrait.height)
        for orientation in [UIDeviceOrientation.landscapeLeft, .landscapeRight] {
            device.orientation = orientation
            XCTAssertEqual(device.orientation, orientation)
            XCTAssertTrue(date.isHittable)
            XCTAssertEqual(app.windows.firstMatch.frame.size, portrait)
        }
    }

    @MainActor
    func testDiarySummaryStableHeight() {
        continueAfterFailure = false
        let app = XCUIApplication()
        for size in ["UICTContentSizeCategoryL", "UICTContentSizeCategoryXXXL"] {
            app.launchArguments = [
                "-expcalcSmokeTest", "-slowDiaryFixture", "-expcalc.proMode", "YES",
                "-UIPreferredContentSizeCategoryName", size
            ]
            app.launch()
            let placeholder = app.descendants(matching: .any)["diary.summaryPlaceholder"].firstMatch
            XCTAssertTrue(placeholder.waitForExistence(timeout: 5))
            let meals = app.staticTexts["Приёмы пищи"]
            let before = meals.frame.minY
            XCTAssertTrue(placeholder.exists)
            XCTAssertTrue(app.buttons["diary.calorieGoal"].waitForExistence(timeout: 12))
            XCTAssertTrue(placeholder.waitForNonExistence(timeout: 12))
            XCTAssertEqual(meals.frame.minY, before, accuracy: 1, size)
            app.terminate()
        }
    }

    @MainActor
    func testDiaryRelaunchWithoutNetwork() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        // A relaunch must read the same isolated account's cache.
        app.launchEnvironment["EXPOTION_FIXTURE_USER"] = UUID().uuidString
        app.launch()
        let meal = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Гречка", "150")).firstMatch
        XCTAssertTrue(meal.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["diary.calorieGoal"].waitForExistence(timeout: 8))
        app.terminate()
        app.launchArguments.append("-offlineDiaryFixture")
        app.launch()
        let close = app.buttons["connection.offline"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Повторить снова"].exists)
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Показаны сохранённые данные · Обновить"].exists)
        XCTAssertTrue(app.buttons["diary.calorieGoal"].exists)
        XCTAssertTrue(meal.exists)
        XCTAssertTrue(app.staticTexts["165"].exists)
    }

    @MainActor
    func testCreateProductWithAIFromMenuAndSavePortion() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()

        app.buttons["tracker.menu"].tap()
        app.buttons["Создать продукт"].tap()
        let name = "TestMenuProduct"
        let editorName = app.textFields["newProduct.name"]
        XCTAssertTrue(editorName.waitForExistence(timeout: 8))
        editorName.tap()
        editorName.typeText(name)
        app.buttons["Заполнить через AI"].tap()
        app.alerts.buttons["Не разрешать"].tap()
        XCTAssertTrue(app.buttons["Заполнить через AI"].exists)
        app.buttons["Заполнить через AI"].tap()
        app.alerts.buttons["Разрешить"].tap()
        let estimate = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Высокая уверенность оценки")).firstMatch
        XCTAssertTrue(estimate.waitForExistence(timeout: 8))
        XCTAssertEqual(app.textFields["Бренд"].value as? String, "QA")
        let create = app.buttons["saveNewProduct"]
        XCTAssertTrue(create.isEnabled)
        create.tap()

        let amount = app.textFields["foodAmount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 8))
        amount.tap()
        amount.typeText("5")
        XCTAssertTrue(app.buttons["saveFoodAmount"].isEnabled)
        saveFromNumberPad(app.buttons["saveFoodAmount"], in: app)
        let createdRow = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", name, "5 г")).firstMatch
        XCTAssertTrue(createdRow.waitForExistence(timeout: 8))
    }

    @MainActor
    func testCreateProductFromSearchAndReturnToResults() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()

        app.buttons["tracker.search"].tap()
        let search = app.textFields["foodSearch"]
        assertSearchAboveKeyboard(search, in: app)
        search.typeText("TestSearchProduct")
        app.buttons["food.menu"].tap()
        let create = app.buttons["Создать продукт"]
        XCTAssertTrue(create.waitForExistence(timeout: 8))
        create.tap()
        createProduct(app)

        XCTAssertTrue(app.textFields["foodAmount"].waitForExistence(timeout: 8))
        app.buttons["food.changeProduct"].tap()
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        XCTAssertEqual(search.value as? String, "TestSearchProduct")
    }

    @MainActor
    private func createProduct(_ app: XCUIApplication) {
        for label in ["Белки, г", "Жиры, г", "Углеводы, г"] {
            let field = app.textFields[label]
            XCTAssertTrue(field.waitForExistence(timeout: 8))
            field.tap()
            field.typeText("5")
        }
        let save = app.buttons["saveNewProduct"]
        XCTAssertTrue(save.isEnabled)
        save.tap()
    }

    @MainActor
    func testActionSpacingTracksTextSize() {
        continueAfterFailure = false
        let app = XCUIApplication()
        var previousStep: CGFloat = 0
        for size in ["UICTContentSizeCategoryL", "UICTContentSizeCategoryAccessibilityM"] {
            app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "NO",
                                   "-UIPreferredContentSizeCategoryName", size]
            app.launch()
            app.buttons["meal.add.breakfast"].tap()
            assertSearchAboveKeyboard(app.textFields["foodSearch"], in: app)
            let camera = app.buttons["food.mode.camera"]
            let barcode = app.buttons["food.mode.barcode"]
            let voice = app.buttons["food.mode.voice"]
            let step = barcode.frame.midX - camera.frame.midX
            XCTAssertEqual(step, voice.frame.midX - barcode.frame.midX, accuracy: 1)
            XCTAssertGreaterThan(step, previousStep)
            previousStep = step
            app.terminate()
        }
    }

    @MainActor
    func testUnifiedCamera() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "NO", "-labelFixture"]
        app.launch()
        app.buttons["meal.add.breakfast"].tap()
        let search = app.textFields["foodSearch"]
        assertSearchAboveKeyboard(search, in: app)
        let camera = app.buttons["food.mode.camera"]
        XCTAssertTrue(camera.isHittable)
        let initialActions = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.mode.'")).allElementsBoundByIndex
        XCTAssertEqual(initialActions.count, 6)
        let steps = zip(initialActions, initialActions.dropFirst()).map { $1.frame.midX - $0.frame.midX }
        XCTAssertLessThanOrEqual((steps.max() ?? 0) - (steps.min() ?? 0), 2)
        XCTAssertTrue(app.buttons["food.basket"].exists)
        XCTAssertTrue(app.buttons["food.finish"].exists)
        search.typeText("g")
        XCTAssertTrue(camera.waitForNonExistence(timeout: 3))
        search.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertTrue(camera.waitForExistence(timeout: 3))
        search.typeText("grech")
        XCTAssertTrue(camera.waitForNonExistence(timeout: 3))
        let row = app.buttons["food.result.buckwheat"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.swipeUp()
        XCTAssertTrue(camera.waitForExistence(timeout: 5))
        let actions = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.mode.'")).allElementsBoundByIndex
        XCTAssertEqual(actions.map(\.label), ["Поиск", "Камера", "Штрихкод", "Голос", "Создать", "Блюдо"])
        let position = camera.frame
        row.swipeUp()
        XCTAssertEqual(camera.frame, position)
        let apply = app.buttons["camera.applyNutrition"]
        camera.tap()
        XCTAssertTrue(apply.waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["barcode.camera.manual"].exists)
        let back = app.buttons["barcode.camera.back"]
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5))
        app.buttons["food.mode.barcode"].tap()
        XCTAssertTrue(apply.waitForExistence(timeout: 6))
        apply.tap()
        XCTAssertTrue(app.textFields["newProduct.name"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.textFields["Калории"].value as? String, "245")
        XCTAssertEqual(app.textFields["Белки, г"].value as? String, "10")
        XCTAssertEqual(app.textFields["Жиры, г"].value as? String, "5")
        XCTAssertEqual(app.textFields["Углеводы, г"].value as? String, "40")
    }

    @MainActor
    func testOpenBarcodeFromProMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()

        app.buttons["tracker.menu"].tap()
        let barcode = app.buttons["Отсканировать штрихкод"]
        XCTAssertTrue(barcode.waitForExistence(timeout: 8))
        XCTAssertGreaterThanOrEqual(barcode.frame.height, 50)
        barcode.tap()
        let manual = app.buttons["barcode.camera.manual"]
        let back = app.buttons["barcode.camera.back"]
        XCTAssertTrue(manual.waitForExistence(timeout: 8))
        XCTAssertTrue(back.exists)
        XCTAssertGreaterThan(manual.frame.midX, back.frame.midX)
        XCTAssertGreaterThan(manual.frame.minY, app.frame.height * 0.25)
        manual.tap()
        assertSearchAboveKeyboard(app.textFields["barcode-input"], in: app)
    }

    @MainActor
    func testBarcodeSearchWaitsForTapAndPreservesLeadingZeros() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()

        app.buttons["tracker.search"].tap()
        let search = app.textFields["foodSearch"]
        assertSearchAboveKeyboard(search, in: app)
        search.typeText("00123456")
        XCTAssertTrue(app.buttons["food.result.barcode-short"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.textFields["foodAmount"].exists)
        search.typeText("78901")
        let result = app.buttons["food.result.barcode-known"]
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["food.result.barcode-short"].exists)
        XCTAssertEqual(search.value as? String, "0012345678901")
        XCTAssertFalse(app.textFields["foodAmount"].exists)
        result.tap()
        XCTAssertTrue(app.textFields["foodAmount"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testBarcodeFromProductDraftReturnsWithoutLosingFields() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()

        app.buttons["tracker.menu"].tap()
        app.buttons["Создать продукт"].tap()
        let name = app.textFields["newProduct.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        name.tap()
        name.typeText("Draft barcode")
        let brand = app.textFields["Бренд"]
        brand.tap()
        brand.typeText("Draft brand")
        let scan = app.buttons["newProduct.scanBarcode"]
        if !scan.isHittable { app.swipeUp() }
        scan.tap()
        let cameraBack = app.buttons["barcode.camera.back"]
        XCTAssertTrue(cameraBack.waitForExistence(timeout: 8))
        cameraBack.tap()
        XCTAssertTrue(scan.waitForExistence(timeout: 8))
        XCTAssertEqual(name.value as? String, "Draft barcode")

        scan.tap()
        XCTAssertTrue(app.buttons["barcode.camera.manual"].waitForExistence(timeout: 5))
        app.buttons["barcode.camera.manual"].tap()
        let manual = app.textFields["barcode-input"]
        assertSearchAboveKeyboard(manual, in: app)
        manual.typeText("0012345678901")
        let result = app.buttons["barcode.lookup.result"]
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        XCTAssertFalse(app.textFields["foodAmount"].exists)
        result.tap()
        XCTAssertTrue(app.staticTexts["Йогурт по штрихкоду"].waitForExistence(timeout: 8))
        app.buttons["newProduct.portionBack"].tap()
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        XCTAssertEqual(name.value as? String, "Draft barcode")
        XCTAssertEqual(brand.value as? String, "Draft brand")

        scan.tap()
        XCTAssertTrue(app.buttons["barcode.camera.manual"].waitForExistence(timeout: 5))
        app.buttons["barcode.camera.manual"].tap()
        assertSearchAboveKeyboard(manual, in: app)
        manual.typeText("00009999")
        let useCode = app.buttons["barcode.lookup.useCode"]
        XCTAssertTrue(useCode.waitForExistence(timeout: 8))
        useCode.tap()
        let barcodeField = app.textFields["newProduct.barcode"]
        XCTAssertTrue(barcodeField.waitForExistence(timeout: 8))
        XCTAssertEqual(barcodeField.value as? String, "00009999")
        XCTAssertEqual(name.value as? String, "Draft barcode")
        XCTAssertEqual(brand.value as? String, "Draft brand")
    }

    @MainActor
    func testDiaryCalendarAndSwipeScreenToChangeDays() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()

        let calendar = app.buttons["diary.calendar"]
        XCTAssertTrue(calendar.waitForExistence(timeout: 8))
        calendar.tap()
        let close = app.buttons["Закрыть календарь"]
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        XCTAssertTrue(close.isHittable)
        XCTAssertTrue(app.staticTexts["Дата"].exists)
        close.tap()

        let dateControlsY = (calendar.frame.midY - app.frame.minY) / app.frame.height
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.21, dy: dateControlsY))
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: dateControlsY))
        let next = app.buttons["Следующий день"]
        XCTAssertFalse(next.isEnabled)
        left.press(forDuration: 0.05, thenDragTo: right)
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: next)
        waitForExpectations(timeout: 8)

        let goal = app.buttons["diary.calorieGoal"]
        expectation(for: NSPredicate(format: "label MATCHES %@", ".*1[^0-9]?800.*"), evaluatedWith: goal)
        waitForExpectations(timeout: 8)
        right.press(forDuration: 0.05, thenDragTo: left)
        expectation(for: NSPredicate(format: "enabled == false"), evaluatedWith: next)
        waitForExpectations(timeout: 8)

        let meal = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Гречка", "150")).firstMatch
        XCTAssertTrue(meal.waitForExistence(timeout: 8))
        let water = app.descendants(matching: .any)["water.summary"].firstMatch
        XCTAssertTrue(water.exists)
        XCTAssertLessThan(meal.frame.midY, water.frame.midY)
        if !meal.isHittable { app.swipeUp() }
        XCTAssertFalse(next.isEnabled)
        meal.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: meal.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.5)))
        XCTAssertTrue(app.buttons["Удалить"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testClosingMealDeleteDoesNotChangeDay() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()

        let meal = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Гречка", "150")).firstMatch
        XCTAssertTrue(meal.waitForExistence(timeout: 8))
        if !meal.isHittable { app.swipeUp() }
        let day = app.staticTexts["diary.day"]
        let originalDay = day.label
        let rowY = (meal.frame.midY - app.frame.minY) / app.frame.height
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: rowY))
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: rowY))

        meal.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: meal.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.5)))
        let delete = app.buttons["Удалить"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        left.press(forDuration: 0.05, thenDragTo: right)
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: delete)
        waitForExpectations(timeout: 5)
        XCTAssertEqual(day.label, originalDay)
        XCTAssertTrue(meal.exists)

        left.press(forDuration: 0.05, thenDragTo: right)
        expectation(for: NSPredicate(format: "label != %@", originalDay), evaluatedWith: day)
        waitForExpectations(timeout: 5)
    }

    @MainActor
    func testRemoveFocusedServing() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()
        app.buttons["tracker.menu"].tap()
        app.buttons["Создать продукт"].tap()
        let add = app.buttons["newProduct.addServing"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        let title = app.textFields["newProduct.servingName"]
        for editWeight in [false, true] {
            if !add.isHittable { app.swipeUp() }
            add.tap()
            app.buttons["Своё название порции"].firstMatch.tap()
            XCTAssertTrue(title.waitForExistence(timeout: 5))
            title.tap()
            if editWeight {
                title.typeText("Cup")
                let grams = app.textFields["newProduct.customWeight"]
                grams.tap()
                grams.typeText("75")
            }
            app.buttons[editWeight ? "Удалить · Cup" : "Удалить · Название порции"].tap()
            XCTAssertTrue(title.waitForNonExistence(timeout: 4))
            XCTAssertTrue(add.exists)
            XCTAssertEqual(app.state, .runningForeground)
        }
    }

    @MainActor
    func testCustomServing() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "NO"]
        app.launch()
        app.buttons["meal.add.breakfast"].tap()
        let search = app.textFields["foodSearch"]
        assertSearchAboveKeyboard(search, in: app)
        search.typeText("grech")
        app.buttons["food.result.buckwheat"].tap()
        let amount = app.textFields["foodAmount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.typeText("150")
        let picker = app.segmentedControls["food.meal"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.buttons.count, 4)
        XCTAssertTrue(picker.buttons["Завтрак"].isSelected)
        picker.buttons["Перекус"].tap()
        XCTAssertTrue(picker.buttons["Перекус"].isSelected)
        app.buttons["food.editCopy"].tap()
        let name = app.textFields["newProduct.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Гречка")
        XCTAssertFalse(app.textFields["newProduct.barcode"].exists)
        let addUnit = app.buttons["newProduct.addServing"]
        if !addUnit.isHittable { app.swipeUp() }
        addUnit.tap()
        app.buttons["Своё название порции"].firstMatch.tap()
        let title = app.textFields["newProduct.servingName"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("My Bowl")
        let grams = app.textFields["newProduct.customWeight"]
        grams.tap()
        grams.typeText("75")
        let save = app.buttons["saveNewProduct"]
        if !save.isHittable { app.swipeUp() }
        save.tap()
        let portion = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "My Bowl", "75")).firstMatch
        XCTAssertTrue(portion.waitForExistence(timeout: 6))
        portion.tap()
        XCTAssertEqual(app.textFields["foodAmount"].value as? String, "2")
        XCTAssertTrue(picker.buttons["Перекус"].isSelected)
        let add = app.buttons["saveFoodAmount"]
        if !add.isHittable { app.swipeUp() }
        add.tap()
        let basket = app.buttons["food.basket"]
        XCTAssertTrue(basket.waitForExistence(timeout: 5))
        XCTAssertEqual(basket.value as? String, "1")
    }

    @MainActor
    func testCopyProductAndSelectSnack() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()
        let meal = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Гречка", "150")).firstMatch
        XCTAssertTrue(meal.waitForExistence(timeout: 8))
        if !meal.isHittable { app.swipeUp() }
        meal.tap()
        let picker = app.segmentedControls["food.meal"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.buttons.count, 4)
        XCTAssertTrue(picker.buttons["Завтрак"].isSelected)
        picker.buttons["Перекус"].tap()
        XCTAssertTrue(picker.buttons["Перекус"].isSelected)
        app.buttons["food.editCopy"].tap()
        let name = app.textFields["newProduct.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Гречка")
        XCTAssertFalse(app.textFields["newProduct.barcode"].exists)
        let addUnit = app.buttons["newProduct.addServing"]
        if !addUnit.isHittable { app.swipeUp() }
        addUnit.tap()
        app.buttons["Порция"].firstMatch.tap()
        let mass = app.textFields["newProduct.serving.portion"]
        XCTAssertTrue(mass.waitForExistence(timeout: 5))
        let create = app.buttons["saveNewProduct"]
        XCTAssertFalse(create.isEnabled)
        mass.tap()
        mass.typeText("75")
        if !create.isHittable { app.swipeUp() }
        create.tap()
        let portion = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Порция", "75")).firstMatch
        XCTAssertTrue(portion.waitForExistence(timeout: 6))
        portion.tap()
        XCTAssertEqual(app.textFields["foodAmount"].value as? String, "2")
        XCTAssertTrue(picker.buttons["Перекус"].isSelected)
        app.buttons["saveFoodAmount"].tap()
        let snack = app.buttons["meal.snack"]
        expectation(for: NSPredicate(format: "label CONTAINS %@", "165"), evaluatedWith: snack)
        waitForExpectations(timeout: 8)
        XCTAssertTrue(app.buttons["meal.breakfast"].label.contains("Нет записей"))
    }

    @MainActor
    func testCalorieCatAfterSavingMeal() {
        // 165 kcal already logged + 5,705 g at 110 kcal/100 g = 6,440.5 kcal.
        checkCalorieCat(gramsToAdd: "5705")
    }

    @MainActor
    func testCalorieCatAfterLargeJump() {
        checkCalorieCat(gramsToAdd: "12000")
    }

    @MainActor
    private func checkCalorieCat(gramsToAdd: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()
        let add = app.buttons["meal.add.breakfast"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        add.tap()
        let search = app.textFields["foodSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.typeText("grech")
        let result = app.buttons["food.result.buckwheat"]
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        result.tap()
        let grams = app.textFields["foodAmount"]
        XCTAssertTrue(grams.waitForExistence(timeout: 5))
        grams.typeText(gramsToAdd)
        saveFromNumberPad(app.buttons["saveFoodAmount"], in: app)
        let caption = app.staticTexts["diary.cat.caption"]
        XCTAssertFalse(caption.exists)
        app.buttons["food.finish"].tap()
        XCTAssertTrue(caption.waitForExistence(timeout: 8))
        XCTAssertEqual(caption.label, "найс хаваешь")
        let close = app.buttons["diary.cat.close"]
        XCTAssertGreaterThan(close.frame.minY, app.frame.height / 2)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.lifetime = .keepAlways
        self.add(screenshot)
        close.tap()
        XCTAssertTrue(caption.waitForNonExistence(timeout: 5))
        app.swipeDown()
        XCTAssertFalse(caption.waitForExistence(timeout: 2))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertFalse(caption.waitForExistence(timeout: 2))
    }

    @MainActor
    func testMealSections() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expotionPreviewMealXP", "-expcalc.proMode", "YES"]
        app.launch()
        let meal = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Гречка", "150")).firstMatch
        XCTAssertTrue(meal.waitForExistence(timeout: 8))
        let breakfast = app.buttons["meal.breakfast"]
        let diary = XCTAttachment(screenshot: app.screenshot())
        diary.name = "MealIcons"
        diary.lifetime = .keepAlways
        add(diary)
        breakfast.tap()
        XCTAssertFalse(meal.exists)
        breakfast.tap()
        XCTAssertTrue(meal.waitForExistence(timeout: 3))
        meal.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: meal.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)))
        let undo = app.buttons["recordDeletion.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        XCTAssertFalse(meal.exists)
        undo.tap()
        XCTAssertTrue(meal.waitForExistence(timeout: 3))
        meal.press(forDuration: 0.8)
        app.buttons["Перенести"].tap()
        app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Обед", "meal.lunch")).firstMatch.tap()
        let lunch = app.buttons["meal.lunch"]
        expectation(for: NSPredicate(format: "label CONTAINS %@", "ккал"), evaluatedWith: lunch)
        waitForExpectations(timeout: 5)
        let add = app.buttons["meal.add.dinner"]
        if !add.isHittable { app.swipeUp() }
        add.tap()
        let search = app.textFields["foodSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        search.typeText("grech")
        let result = app.buttons["food.result.buckwheat"]
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        result.tap()
        let grams = app.textFields["foodAmount"]
        XCTAssertTrue(grams.waitForExistence(timeout: 5))
        XCTAssertTrue(app.segmentedControls["food.meal"].buttons["Ужин"].isSelected)
        grams.typeText("125")
        XCTAssertTrue(app.buttons["saveFoodAmount"].isHittable)
        XCTAssertLessThan(app.buttons["saveFoodAmount"].frame.maxY, app.staticTexts["сейчас"].frame.minY)
        saveFromNumberPad(app.buttons["saveFoodAmount"], in: app)
        app.buttons["food.finish"].tap()
        let dinner = app.buttons["meal.dinner"]
        expectation(for: NSPredicate(format: "label CONTAINS %@", "ккал"), evaluatedWith: dinner)
        waitForExpectations(timeout: 8)
    }

    @MainActor
    private func enterGoal(_ value: String, in field: XCUIElement, app: XCUIApplication) {
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        if !field.isHittable { app.swipeUp() }
        let previous = field.value as? String ?? ""
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        if !previous.isEmpty && previous != field.placeholderValue {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count))
        }
        field.typeText(value)
        XCTAssertEqual(field.value as? String, value)
        dismissGoalKeyboard(in: app)
    }

    @MainActor
    private func dismissGoalKeyboard(in app: XCUIApplication) {
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["goals.keyboardDone"].exists)
        let bounds = app.frame
        let y = (keyboard.frame.minY - bounds.minY - 28) / bounds.height
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: y)).tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3))
    }

    @MainActor
    func testReplayWelcomeWithExistingGoals() {
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expotionPreviewWelcome"]
        app.launch()
        let calculate = app.buttons["goals.calculate"]
        XCTAssertTrue(calculate.waitForExistence(timeout: 8))
        for name in ["FirstCycle", "NextCycle"] {
            Thread.sleep(forTimeInterval: name == "FirstCycle" ? 0.6 : 4.4)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        calculate.tap()
        XCTAssertTrue(app.textFields["goals.height"].waitForExistence(timeout: 5))
        app.buttons["Закрыть"].firstMatch.tap()
        XCTAssertTrue(app.textFields["goals.height"].waitForNonExistence(timeout: 4))
        XCTAssertFalse(calculate.waitForExistence(timeout: 2))
    }

    @MainActor
    func testGoalButtonEdges() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest"]
        app.launch()
        let goal = app.buttons["diary.calorieGoal"]
        XCTAssertTrue(goal.waitForExistence(timeout: 8))
        goal.tap()
        let parameters = app.buttons["goals.parameters"]
        XCTAssertTrue(parameters.waitForExistence(timeout: 4))
        for x in [0.12, 0.88] {
            if x > 0.5 {
                app.textFields["goals.calories"].tap()
                XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
                if !parameters.isHittable { app.swipeUp() }
            }
            parameters.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap()
            XCTAssertTrue(app.textFields["goals.height"].waitForExistence(timeout: 2))
            app.buttons["Назад"].firstMatch.tap()
            XCTAssertTrue(parameters.waitForExistence(timeout: 3))
        }
    }

    @MainActor
    func testTeenGoal() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest"]
        app.launch()
        let goals = app.buttons["diary.calorieGoal"]
        XCTAssertTrue(goals.waitForExistence(timeout: 8))
        goals.tap()
        app.buttons["goals.parameters"].tap()
        enterGoal("150", in: app.textFields["goals.height"], app: app)
        enterGoal("15", in: app.textFields["goals.age"], app: app)
        enterGoal("45", in: app.textFields["goals.weight"], app: app)
        let toggle = app.switches["goals.knowsMaintenance"]
        XCTAssertFalse(app.textFields["goals.known"].exists)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        enterGoal("2100", in: app.textFields["goals.known"], app: app)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertTrue(app.textFields["goals.known"].waitForNonExistence(timeout: 3))
        app.buttons["goals.next"].coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5)).tap()
        let cal = app.textFields["goals.calories"]
        XCTAssertTrue(cal.waitForExistence(timeout: 5))
        XCTAssertEqual(cal.value as? String, "2171")
        let modes = app.segmentedControls["goals.mode"]
        let slider = app.sliders["goals.speed"]
        XCTAssertTrue(slider.waitForExistence(timeout: 3))
        for (title, position) in [("Похудение", 0.375), ("Набор", 0.625), ("Поддержание", 0.5)] {
            modes.buttons[title].tap()
            XCTAssertTrue(modes.buttons[title].isSelected)
            XCTAssertEqual(Double(slider.normalizedSliderPosition), position, accuracy: 0.02)
            XCTAssertEqual(cal.value as? String, "2171")
        }
        slider.adjust(toNormalizedSliderPosition: 0.32)
        XCTAssertTrue(modes.buttons["Похудение"].isSelected)
        XCTAssertEqual(cal.value as? String, "2171")
    }

    @MainActor
    func testBeyondPaceScale() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalcGoalSetupTest"]
        app.launch()
        XCTAssertTrue(app.buttons["goals.calculate"].waitForExistence(timeout: 8))
        app.segmentedControls["goals.mode"].buttons["Похудение"].tap()
        app.buttons["goals.calculate"].tap()
        enterGoal("180", in: app.textFields["goals.height"], app: app)
        enterGoal("29", in: app.textFields["goals.age"], app: app)
        enterGoal("75", in: app.textFields["goals.weight"], app: app)
        app.switches["goals.knowsMaintenance"].coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        enterGoal("2669", in: app.textFields["goals.known"], app: app)
        app.buttons["goals.next"].tap()
        let cal = app.textFields["goals.calories"]
        let modes = app.segmentedControls["goals.mode"]
        let slider = app.sliders["goals.speed"]
        XCTAssertTrue(slider.waitForExistence(timeout: 4))
        enterGoal("1", in: cal, app: app)
        let warning = app.descendants(matching: .any)["goals.warning"].firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout: 3))
        XCTAssertEqual(slider.normalizedSliderPosition, 0, accuracy: 0.01)
        XCTAssertTrue(modes.buttons["Похудение"].isSelected)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '2.43' OR label CONTAINS '2,43'")).firstMatch.exists)
        enterGoal("2669", in: cal, app: app)
        XCTAssertTrue(warning.waitForNonExistence(timeout: 3))
        XCTAssertTrue(modes.buttons["Поддержание"].isSelected)
        XCTAssertEqual(slider.normalizedSliderPosition, 0.5, accuracy: 0.01)
        enterGoal("2834", in: cal, app: app)
        XCTAssertTrue(modes.buttons["Набор"].isSelected)
        XCTAssertGreaterThan(slider.normalizedSliderPosition, 0.5)
        XCTAssertLessThan(slider.normalizedSliderPosition, 1)

        for (title, position) in [("Похудение", 0.375), ("Набор", 0.625), ("Поддержание", 0.5)] {
            modes.buttons[title].tap()
            XCTAssertTrue(modes.buttons[title].isSelected)
            XCTAssertEqual(Double(slider.normalizedSliderPosition), position, accuracy: 0.02)
        }
        XCTAssertEqual(cal.value as? String, "2669")
        slider.adjust(toNormalizedSliderPosition: 0.67)
        XCTAssertTrue(modes.buttons["Набор"].isSelected)
        XCTAssertGreaterThan(Int(cal.value as? String ?? "") ?? 0, 2669)
        slider.adjust(toNormalizedSliderPosition: 0.32)
        XCTAssertTrue(modes.buttons["Похудение"].isSelected)
        XCTAssertLessThan(Int(cal.value as? String ?? "") ?? Int.max, 2669)
        let edit = app.buttons["goals.parameters"]
        XCTAssertEqual(edit.label, "Изменить рост и вес")
        if !edit.isHittable { app.swipeUp() }
        edit.tap()
        let height = app.textFields["goals.height"]
        XCTAssertTrue(height.waitForExistence(timeout: 3))
        XCTAssertEqual(height.value as? String, "180")
        XCTAssertEqual(app.textFields["goals.weight"].value as? String, "75")
    }

    @MainActor
    func testGoalParameterRowsAtLargeText() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-expcalcSmokeTest", "-expcalcGoalSetupTest", "-expcalc.proMode", "NO",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"
        ]
        app.launch()
        let calculate = app.buttons["goals.calculate"]
        XCTAssertTrue(calculate.waitForExistence(timeout: 8))
        if !calculate.isHittable { app.swipeUp() }
        calculate.tap()
        let toggle = app.switches["goals.knowsMaintenance"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "GoalParametersLargeText"
        shot.lifetime = .keepAlways
        add(shot)

        // Tap the unit, the title and the space above the value without closing the keyboard.
        let taps: [(String, String, CGFloat, CGFloat)] = [
            ("height", "183", app.frame.width - 46, 0),
            ("age", "29", 50, 0),
            ("weight", "104", app.frame.width - 88, -19)
        ]
        for (id, text, x, dy) in taps {
            let field = app.textFields["goals." + id]
            XCTAssertTrue(field.waitForExistence(timeout: 3))
            let previous = field.value as? String ?? ""
            field.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
                .withOffset(CGVector(dx: x - field.frame.minX, dy: dy)).tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
            if !previous.isEmpty && previous != field.placeholderValue {
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count))
            }
            field.typeText(text)
            XCTAssertEqual(field.value as? String, text)
        }
    }

    @MainActor
    func testCalculatedGoalOnboarding() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalcGoalSetupTest"]
        app.launch()
        let calculate = app.buttons["goals.calculate"]
        XCTAssertTrue(calculate.waitForExistence(timeout: 8))
        app.segmentedControls["goals.mode"].buttons["Похудение"].tap()
        calculate.tap()
        enterGoal("183", in: app.textFields["goals.height"], app: app)
        enterGoal("29", in: app.textFields["goals.age"], app: app)
        enterGoal("107", in: app.textFields["goals.weight"], app: app)
        let next = app.buttons["goals.next"]
        if !next.isHittable { app.swipeUp() }
        next.tap()
        let cal = app.textFields["goals.calories"]
        XCTAssertTrue(cal.waitForExistence(timeout: 5))
        XCTAssertEqual(cal.value as? String, "2192")
        enterGoal("95", in: app.textFields["goals.target"], app: app)
        let slider = app.sliders["goals.speed"]
        if !slider.isHittable { app.swipeUp() }
        slider.adjust(toNormalizedSliderPosition: 0.19)
        XCTAssertLessThan(Int(cal.value as? String ?? "") ?? Int.max, 2192)
        XCTAssertTrue(app.segmentedControls["goals.mode"].buttons["Похудение"].isSelected)
        let result = XCTAttachment(screenshot: app.screenshot())
        result.name = "PaceTwoWay"
        result.lifetime = .keepAlways
        add(result)
        let save = app.buttons["goals.save"]
        if !save.isHittable { app.swipeUp() }
        save.tap()
        let goal = app.buttons["diary.calorieGoal"]
        XCTAssertTrue(goal.waitForExistence(timeout: 5))
        goal.tap()
        let parameters = app.buttons["goals.parameters"]
        XCTAssertTrue(parameters.waitForExistence(timeout: 5))
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["goals.target"].value as? String, "95")
        if !parameters.isHittable { app.swipeUp() }
        parameters.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        if !next.isHittable { app.swipeUp() }
        next.tap()
        let target = app.textFields["goals.target"]
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        XCTAssertEqual(target.value as? String, "95")
        XCTAssertTrue(app.sliders["goals.speed"].exists)
    }

    @MainActor
    func testManualGoalOnboarding() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalcGoalSetupTest"]
        app.launch()

        let manual = app.buttons["goals.manual"]
        XCTAssertTrue(manual.waitForExistence(timeout: 8))
        let welcome = XCTAttachment(screenshot: app.screenshot())
        welcome.name = "Приветствие и выбор способа настройки целей"
        welcome.lifetime = .keepAlways
        add(welcome)
        manual.tap()

        enterGoal("30", in: app.textFields["goals.protein"], app: app)
        enterGoal("100", in: app.textFields["goals.fat"], app: app)
        enterGoal("100", in: app.textFields["goals.carbs"], app: app)
        let calories = app.textFields["goals.calories"]
        XCTAssertEqual(calories.value as? String, "1420")
        let manualGoals = XCTAttachment(screenshot: app.screenshot())
        manualGoals.name = "Расчёт калорий по введённым БЖУ"
        manualGoals.lifetime = .keepAlways
        add(manualGoals)

        let save = app.buttons["goals.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        if !save.isHittable { app.swipeUp() }
        save.tap()
        let diaryGoal = app.buttons["diary.calorieGoal"]
        XCTAssertTrue(diaryGoal.waitForExistence(timeout: 8))
        expectation(for: NSPredicate(format: "label MATCHES %@", ".*1[^0-9]?420.*"), evaluatedWith: diaryGoal)
        waitForExpectations(timeout: 8)
    }

    @MainActor
    func testOneCalorieGoal() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest"]
        app.launch()
        let goal = app.buttons["diary.calorieGoal"]
        XCTAssertTrue(goal.waitForExistence(timeout: 8))
        goal.tap()
        let field = app.textFields["goals.calories"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let previous = field.value as? String ?? ""
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count) + "0")
        dismissGoalKeyboard(in: app)
        XCTAssertEqual(field.value as? String, "1")
        let save = app.buttons["goals.save"]
        if !save.isHittable { app.swipeUp() }
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(goal.waitForExistence(timeout: 8))
        goal.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "1")
    }

    @MainActor
    func testEditDailyCalorieGoal() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest"]
        app.launch()

        let goals = app.buttons["diary.calorieGoal"]
        XCTAssertTrue(goals.waitForExistence(timeout: 5))
        XCTAssertNotNil(goals.label.range(of: #"2[^0-9]?000"#, options: .regularExpression))
        goals.tap()

        let calories = app.textFields["goals.calories"]
        XCTAssertTrue(calories.waitForExistence(timeout: 5))
        XCTAssertEqual(calories.value as? String, "2000")
        XCTAssertTrue(app.buttons["goals.parameters"].exists)
        XCTAssertFalse(app.buttons["goals.keto"].exists)
        XCTAssertFalse(app.buttons["goals.standard"].exists)
        XCTAssertFalse(app.textFields["goals.target"].exists)
        XCTAssertFalse(app.textFields["goals.weight"].exists)
        let gain = app.segmentedControls["goals.mode"].buttons["Набор"]
        XCTAssertTrue(gain.exists)
        gain.tap()
        XCTAssertTrue(gain.isSelected)
        XCTAssertFalse(app.sliders["goals.speed"].exists)
        XCTAssertEqual(app.buttons["goals.parameters"].label, "Рассчитать цель")
        enterGoal("2345", in: calories, app: app)
        XCTAssertFalse(app.buttons["goals.balance"].exists)
        let exact = NSPredicate { _, _ in
            let values = ["protein", "fat", "carbs"].compactMap { key in
                (app.textFields["goals." + key].value as? String).flatMap {
                    Double($0.replacingOccurrences(of: ",", with: "."))
                }
            }
            guard values.count == 3 else { return false }
            return abs(4 * values[0] + 9 * values[1] + 4 * values[2] - 2345) < 0.001
        }
        expectation(for: exact, evaluatedWith: calories)
        waitForExpectations(timeout: 5)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "ManualCalories"
        shot.lifetime = .keepAlways
        add(shot)
        let save = app.buttons["goals.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        if !save.isHittable { app.swipeUp() }
        save.tap()

        let todayGoal = NSPredicate(format: "label MATCHES %@", ".*2[^0-9]?345.*")
        expectation(for: todayGoal, evaluatedWith: goals)
        waitForExpectations(timeout: 8)
        goals.tap()
        XCTAssertTrue(calories.waitForExistence(timeout: 5))
        XCTAssertEqual(calories.value as? String, "2345")
        XCTAssertTrue(gain.isSelected)
        app.buttons["goals.parameters"].tap()
        XCTAssertTrue(app.textFields["goals.height"].waitForExistence(timeout: 5))
        app.buttons["Назад"].firstMatch.tap()
        XCTAssertTrue(calories.waitForExistence(timeout: 5))
        XCTAssertEqual(calories.value as? String, "2345")
        app.buttons["Закрыть"].tap()

        app.buttons["Предыдущий день"].tap()
        let historicalGoal = NSPredicate(format: "label MATCHES %@", ".*1[^0-9]?800.*")
        expectation(for: historicalGoal, evaluatedWith: goals)
        waitForExpectations(timeout: 8)
        app.buttons["Следующий день"].tap()
        expectation(for: todayGoal, evaluatedWith: goals)
        waitForExpectations(timeout: 8)
    }

    @MainActor
    func testSaveWaterWithNumberPadWithoutUndoBanner() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest"]
        app.launch()

        let summary = app.descendants(matching: .any)["water.summary"].firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 8))
        let initialValue = summary.value as? String
        let preset = app.buttons["water.quick.50"]
        for _ in 0..<3 where !preset.isHittable { app.swipeUp() }
        XCTAssertTrue(preset.isHittable)
        preset.tap()
        XCTAssertNotEqual(summary.value as? String, initialValue)
        XCTAssertFalse(app.buttons["Отменить"].exists)

        let afterPreset = summary.value as? String
        app.buttons["Другой объём воды"].tap()
        let amount = app.textFields["water.amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 8))
        amount.tap()
        amount.typeText("137")
        saveFromNumberPad(app.buttons["water.save"], in: app)
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: amount)
        waitForExpectations(timeout: 8)
        XCTAssertNotEqual(summary.value as? String, afterPreset)
        XCTAssertFalse(app.buttons["Отменить"].exists)
    }

    @MainActor
    func testUndoWaterDeletion() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest"]
        app.launch()

        let summary = app.descendants(matching: .any)["water.summary"].firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 8))
        let preset = app.buttons["water.quick.500"]
        for _ in 0..<3 where !preset.isHittable { app.swipeUp() }
        XCTAssertTrue(preset.isHittable)
        preset.tap()
        let volumeAfterAdding = summary.value as? String
        XCTAssertFalse(app.buttons["recordDeletion.undo"].exists)
        summary.tap()

        let waterRows = app.descendants(matching: .any).matching(identifier: "water.entry.500")
        let row = waterRows.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        let count = waterRows.count

        row.swipeLeft()
        app.buttons["Удалить"].tap()
        let undo = app.buttons["recordDeletion.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 2))
        XCTAssertEqual(waterRows.count, count - 1)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Отмена удаления воды"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        undo.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 2))
        XCTAssertEqual(waterRows.count, count)

        app.buttons["Назад"].tap()
        XCTAssertEqual(summary.value as? String, volumeAfterAdding)
    }

    @MainActor
    func testUndoMealDeletionFromEditor() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()

        let meal = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Гречка", "150")).firstMatch
        XCTAssertTrue(meal.waitForExistence(timeout: 8))
        meal.tap()
        let delete = app.buttons["Удалить"]
        XCTAssertTrue(delete.waitForExistence(timeout: 8))
        if !delete.isHittable { app.swipeUp() }
        delete.tap()
        let confirmation = app.sheets.buttons["Удалить"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.tap()

        let undo = app.buttons["recordDeletion.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 2))
        XCTAssertFalse(meal.exists)
        undo.tap()
        XCTAssertTrue(meal.waitForExistence(timeout: 2))
    }

    @MainActor
    func testUndoWeightDeletion() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()

        app.buttons["tracker.tab.dashboard"].tap()
        let row = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "weight.history.")).firstMatch
        for _ in 0..<3 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.isHittable)
        row.swipeLeft()
        let delete = app.buttons["Удалить"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()

        let undo = app.buttons["recordDeletion.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 2))
        XCTAssertFalse(row.exists)
        undo.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 2))
    }

    @MainActor
    func testSearchPortionPrefill() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()
        app.buttons["tracker.search"].tap()
        let field = app.textFields["foodSearch"]
        assertSearchAboveKeyboard(field, in: app)
        let result = app.buttons["food.result.buckwheat"]
        func checkPreview(_ weight: String, _ calories: String) {
            let predicate = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", weight, calories)
            expectation(for: predicate, evaluatedWith: result)
            waitForExpectations(timeout: 5)
        }
        field.typeText("grech 200")
        checkPreview("200 г", "220 ккал")
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3))
        checkPreview("100 г", "110 ккал")
        field.typeText("200")
        checkPreview("200 г", "220 ккал")
        let quick = app.buttons["food.quick.buckwheat"]
        XCTAssertTrue(quick.waitForExistence(timeout: 5))
        quick.tap()
        let input = app.textFields["food.quick.amount"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        XCTAssertEqual(input.value as? String, "200")
        app.buttons["food.result.buckwheat"].tap()
        let amount = app.textFields["foodAmount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        XCTAssertEqual(amount.value as? String, "200")
    }

    @MainActor
    func testStandardMealBasket() {
        checkMealBasket(expert: false)
    }

    @MainActor
    func testExpertMealBasket() {
        checkMealBasket(expert: true)
    }

    @MainActor
    private func checkMealBasket(expert: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", expert ? "YES" : "NO"]
        app.launch()
        app.buttons[expert ? "tracker.search" : "meal.add.breakfast"].tap()
        let search = app.textFields["foodSearch"]
        assertSearchAboveKeyboard(search, in: app)
        search.typeText("grech")
        let quick = app.buttons["food.quick.buckwheat"]
        XCTAssertTrue(quick.waitForExistence(timeout: 5))
        quick.tap()
        let amount = app.textFields["food.quick.amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap()
        amount.typeText("75")
        app.buttons["food.quick.add"].tap()
        let basket = app.buttons["food.basket"]
        XCTAssertEqual(basket.value as? String, "1")
        app.buttons["food.menu"].tap()
        app.buttons["Отсканировать штрихкод"].tap()
        let scannerBack = app.buttons["barcode.camera.back"]
        XCTAssertTrue(scannerBack.waitForExistence(timeout: 5))
        scannerBack.tap()
        XCTAssertTrue(scannerBack.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["food.mode.voice"].waitForExistence(timeout: 5))
        let microphone = app.buttons["food.voice"]
        XCTAssertTrue(microphone.isHittable)
        // XCTest can choose a corner of the rectangular frame outside the circular hit area.
        microphone.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        app.buttons["ai.allow"].tap()
        XCTAssertTrue(app.staticTexts["Запись голосом"].waitForExistence(timeout: 5))
        app.buttons["Закрыть"].firstMatch.tap()
        XCTAssertTrue(basket.waitForExistence(timeout: 5))
        XCTAssertEqual(basket.value as? String, "1")
        search.tap()
        search.typeText("grech")
        app.buttons["food.result.buckwheat"].tap()
        let grams = app.textFields["foodAmount"]
        XCTAssertTrue(grams.waitForExistence(timeout: 5))
        grams.typeText("125")
        saveFromNumberPad(app.buttons["saveFoodAmount"], in: app)
        XCTAssertTrue(basket.waitForExistence(timeout: 5))
        XCTAssertEqual(basket.value as? String, "2")
        basket.tap()
        XCTAssertTrue(app.textFields["food.basket.grams"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["food.basket.close"].tap()
        app.buttons["food.mealMenu"].tap()
        app.buttons["Обед"].firstMatch.tap()
        app.buttons["food.finish"].tap()
        let lunch = app.buttons["meal.lunch"]
        expectation(for: NSPredicate(format: "label CONTAINS %@", "220"), evaluatedWith: lunch)
        waitForExpectations(timeout: 5)
    }

    @MainActor
    func testEmptyFoodHistory() {
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-emptyHistoryFixture", "-expcalc.proMode", "NO"]
        app.launch()
        app.buttons["meal.add.breakfast"].tap()
        let empty = app.staticTexts["food.emptyHistory"]
        XCTAssertTrue(empty.waitForExistence(timeout: 8))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        shot.name = "EmptyHistory"
        add(shot)
        app.segmentedControls["food.onlyMine"].buttons["Мои"].tap()
        XCTAssertTrue(empty.waitForNonExistence(timeout: 3))
        app.segmentedControls["food.onlyMine"].buttons["Все"].tap()
        XCTAssertTrue(empty.waitForExistence(timeout: 3))
        let field = app.textFields["foodSearch"]
        field.tap()
        field.typeText("grech")
        XCTAssertTrue(empty.waitForNonExistence(timeout: 3))
    }

    @MainActor
    func testStandardModeSearchAndProPreference() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest"]
        app.launch()

        let bottomTabs = app.tabBars.firstMatch
        let diaryTab = bottomTabs.buttons["Дневник"]
        let profileTab = bottomTabs.buttons["Профиль"]
        let proProfile = app.buttons["tracker.tab.profile"]
        let regular = app.buttons["feature.search.regular"]
        let quick = app.buttons["feature.search.quick"]

        func openMenuSettings() {
            app.openSettingsRow("profile.proSettings")
            app.openSettingsRow("feature.search")
            XCTAssertTrue(quick.waitForExistence(timeout: 8))
            XCTAssertTrue(regular.exists)
        }

        func returnToProfile() {
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(app.buttons["feature.search"].waitForExistence(timeout: 5))
            app.navigationBars.buttons.firstMatch.tap()
        }

        XCTAssertTrue(app.staticTexts["diary.day"].waitForExistence(timeout: 10))
        if proProfile.exists {
            proProfile.tap()
            openMenuSettings()
            regular.tap()
            XCTAssertTrue(regular.wait(for: \.isSelected, toEqual: true, timeout: 5))
            returnToProfile()
            XCTAssertTrue(diaryTab.waitForExistence(timeout: 8))
            diaryTab.tap()
        }

        XCTAssertTrue(profileTab.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["tracker.add"].exists)
        XCTAssertTrue(bottomTabs.buttons["Дашборд"].exists)
        XCTAssertGreaterThan(bottomTabs.frame.midY, app.frame.midY)
        app.buttons["meal.add.breakfast"].tap()
        let search = app.textFields["foodSearch"]
        assertSearchAboveKeyboard(search, in: app)
        app.buttons["food.openScanner"].tap()
        let back = app.buttons["barcode.camera.back"]
        XCTAssertTrue(back.waitForExistence(timeout: 8))
        back.tap()
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("grech")
        let result = app.buttons["food.result.buckwheat"]
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        XCTAssertLessThan(result.frame.midY, search.frame.midY)
        app.buttons["food.finish"].tap()
        XCTAssertTrue(profileTab.waitForExistence(timeout: 8))
        profileTab.tap()
        openMenuSettings()
        XCTAssertTrue(regular.isSelected)
        XCTAssertFalse(quick.isSelected)
        let preview = XCTAttachment(screenshot: app.screenshot())
        preview.name = "Поиск и меню"
        preview.lifetime = .keepAlways
        add(preview)
        quick.tap()
        XCTAssertTrue(quick.wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertFalse(regular.isSelected)

        app.terminate()
        app.launch()
        XCTAssertTrue(proProfile.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["tracker.search"].exists)
        proProfile.tap()
        openMenuSettings()
        XCTAssertTrue(quick.isSelected)
        XCTAssertFalse(regular.isSelected)
        regular.tap()
        XCTAssertTrue(regular.wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertFalse(quick.isSelected)
        returnToProfile()
        XCTAssertTrue(profileTab.waitForExistence(timeout: 8))
    }

    @MainActor
    func testSearchAddPortionAndOpenDashboard() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-expcalcSmokeTest", "-expcalc.proMode", "YES"]
        app.launch()

        let trackerNavigation = app.staticTexts["diary.day"]
        XCTAssertTrue(trackerNavigation.waitForExistence(timeout: 10))

        app.buttons["diary.calendar"].tap()
        let closeCalendar = app.buttons["Закрыть календарь"]
        XCTAssertTrue(closeCalendar.waitForExistence(timeout: 8))
        closeCalendar.tap()

        let openSearch = app.buttons["tracker.search"]
        let menu = app.buttons["tracker.menu"]
        let diaryTab = app.buttons["tracker.tab.diary"]
        XCTAssertTrue(openSearch.exists)
        XCTAssertTrue(menu.exists)
        XCTAssertTrue(diaryTab.exists)
        XCTAssertLessThan(diaryTab.frame.midY, openSearch.frame.midY)

        app.buttons["tracker.voice"].tap()
        app.buttons["ai.allow"].tap()
        XCTAssertTrue(app.staticTexts["Запись голосом"].waitForExistence(timeout: 8))
        // Voice recording starts automatically when microphone permission is available.
        let recordingControl = app.buttons.matching(NSPredicate(
            format: "label IN %@", ["Начать запись", "Остановить запись"]
        )).firstMatch
        XCTAssertTrue(recordingControl.waitForExistence(timeout: 5))
        XCTAssertTrue(recordingControl.isHittable)
        XCTAssertGreaterThan(recordingControl.frame.midY, app.frame.height * 0.75)
        let voiceScreenshot = XCTAttachment(screenshot: app.screenshot())
        voiceScreenshot.name = "Панель голосовой записи"
        voiceScreenshot.lifetime = .keepAlways
        add(voiceScreenshot)
        app.buttons["Закрыть"].tap()

        menu.tap()
        app.buttons["Создать блюдо"].tap()
        XCTAssertTrue(app.staticTexts["Новое блюдо"].waitForExistence(timeout: 8))
        app.buttons["Закрыть"].tap()

        menu.tap()
        app.buttons["Создать продукт"].tap()
        XCTAssertTrue(app.staticTexts["Новый продукт"].waitForExistence(timeout: 8))
        app.buttons["Закрыть"].tap()

        app.buttons["tracker.openScanner"].tap()
        let closeCamera = app.buttons["barcode.camera.back"]
        XCTAssertTrue(closeCamera.waitForExistence(timeout: 8))
        closeCamera.tap()

        let search = app.textFields["foodSearch"]
        XCTAssertTrue(openSearch.waitForExistence(timeout: 8))
        openSearch.tap()
        assertSearchAboveKeyboard(search, in: app)
        let searchScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        searchScreenshot.name = "Панель над клавиатурой"
        searchScreenshot.lifetime = .keepAlways
        add(searchScreenshot)
        app.buttons["food.openScanner"].tap()
        XCTAssertTrue(closeCamera.waitForExistence(timeout: 8))
        XCTAssertGreaterThan(app.buttons["barcode.camera.manual"].frame.midX, closeCamera.frame.midX)
        closeCamera.tap()
        search.tap()
        search.typeText("grech")

        let result = app.buttons["food.result.buckwheat"]
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        XCTAssertLessThan(result.frame.midY, search.frame.midY)
        let close = app.buttons["food.close"]
        XCTAssertTrue(app.buttons["food.basket"].exists)
        XCTAssertTrue(app.buttons["food.finish"].exists)
        result.tap()

        let grams = app.textFields["foodAmount"]
        XCTAssertTrue(grams.waitForExistence(timeout: 5))
        let change = app.buttons["food.changeProduct"]
        XCTAssertTrue(change.exists)
        XCTAssertTrue(close.isHittable)
        XCTAssertLessThan(change.frame.midX, close.frame.midX)
        XCTAssertEqual(change.frame.midY, close.frame.midY, accuracy: 1)
        XCTAssertEqual(change.frame.size, close.frame.size)
        XCTAssertEqual(grams.value as? String, "0")
        XCTAssertFalse(app.buttons["100 г"].exists)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
        grams.typeText("125")
        XCTAssertEqual(grams.value as? String, "125")
        app.buttons["food.changeProduct"].tap()
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        XCTAssertEqual(search.value as? String, "grech")
        let alternate = app.buttons["food.result.buckwheat-dry"]
        XCTAssertTrue(alternate.waitForExistence(timeout: 8))
        alternate.tap()
        XCTAssertTrue(grams.waitForExistence(timeout: 8))
        XCTAssertEqual(grams.value as? String, "125")
        app.buttons["food.changeProduct"].tap()
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        result.tap()
        XCTAssertTrue(grams.waitForExistence(timeout: 8))
        XCTAssertEqual(grams.value as? String, "125")
        XCTAssertFalse(app.buttons["Готово"].exists)
        XCTAssertTrue(app.staticTexts["сейчас"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["осталось"].exists)
        let save = app.buttons["saveFoodAmount"]
        saveFromNumberPad(save, in: app)
        app.buttons["food.finish"].tap()

        XCTAssertTrue(trackerNavigation.waitForExistence(timeout: 8))
        let addedPortion = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Гречка", "125")).firstMatch
        XCTAssertTrue(addedPortion.waitForExistence(timeout: 8))
        let diaryScreenshot = XCTAttachment(screenshot: app.screenshot())
        diaryScreenshot.name = "Сетка карточек дневника"
        diaryScreenshot.lifetime = .keepAlways
        add(diaryScreenshot)
        app.swipeUp() // Bring the row above the floating search bar on compact screens.
        addedPortion.tap()
        XCTAssertTrue(change.waitForExistence(timeout: 8))
        XCTAssertTrue(close.exists)
        XCTAssertEqual(change.frame.midY, close.frame.midY, accuracy: 1)
        XCTAssertEqual(change.frame.size, close.frame.size)
        XCTAssertLessThan(change.frame.midY, grams.frame.minY)
        XCTAssertFalse(app.buttons["200 г"].exists)
        change.tap()
        assertSearchAboveKeyboard(search, in: app)
        search.tap()
        search.typeText("grech")
        let replacement = app.buttons["food.result.buckwheat-dry"]
        XCTAssertTrue(replacement.waitForExistence(timeout: 8))
        replacement.tap()
        XCTAssertTrue(grams.waitForExistence(timeout: 8))
        XCTAssertEqual(grams.value as? String, "125")
        let unitMenu = app.buttons["food.serving"]
        XCTAssertTrue(unitMenu.exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Порция")).firstMatch.exists)
        if !save.isHittable { app.swipeUp() }
        save.tap()
        let edited = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Гречка сухая", "125")).firstMatch
        XCTAssertTrue(edited.waitForExistence(timeout: 8))
        edited.swipeLeft()
        let delete = app.buttons["Удалить"]
        XCTAssertTrue(delete.waitForExistence(timeout: 8))
        delete.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: edited)
        waitForExpectations(timeout: 8)

        let dashboard = app.buttons["tracker.tab.dashboard"]
        XCTAssertTrue(dashboard.exists)
        dashboard.tap()
        let weightTitle = app.staticTexts["Вес"]
        let dashboardBack = app.buttons["dashboard.back"]
        let dashboardAddWeight = app.buttons["dashboard.addWeight"]
        XCTAssertTrue(weightTitle.waitForExistence(timeout: 8))
        XCTAssertTrue(dashboardBack.exists)
        XCTAssertTrue(dashboardAddWeight.exists)
        XCTAssertEqual(dashboardBack.frame.size, dashboardAddWeight.frame.size)
        XCTAssertEqual(weightTitle.frame.midX, (dashboardBack.frame.midX + dashboardAddWeight.frame.midX) / 2, accuracy: 1)
        dashboardAddWeight.tap()
        let weightDate = app.buttons["weight.openCalendar"]
        XCTAssertTrue(weightDate.waitForExistence(timeout: 8))
        weightDate.tap()
        XCTAssertTrue(closeCalendar.waitForExistence(timeout: 8))
        closeCalendar.tap()
        app.buttons["Закрыть"].tap()
        XCTAssertFalse(app.buttons["Выйти"].exists)
        dashboardBack.tap()
        XCTAssertTrue(app.staticTexts["Приёмы пищи"].waitForExistence(timeout: 8))
        app.buttons["tracker.tab.profile"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["profile.account"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Expotion юнит")).firstMatch.exists)
        XCTAssertTrue(app.buttons["Выйти"].exists)
        XCTAssertTrue(diaryTab.exists)
        let profileScreenshot = XCTAttachment(screenshot: app.screenshot())
        profileScreenshot.name = "Профиль ExpCalc"
        profileScreenshot.lifetime = .keepAlways
        XCTContext.runActivity(named: "Вид профиля") { activity in
            activity.add(profileScreenshot)
        }
        app.buttons["Цели"].tap()
        XCTAssertTrue(app.textFields["goals.calories"].waitForExistence(timeout: 8))
    }

    @MainActor
    private func saveFromNumberPad(_ save: XCUIElement, in app: XCUIApplication) {
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        XCTAssertTrue(keyboard.keys["1"].exists || keyboard.buttons["1"].exists)
        XCTAssertFalse(keyboard.keys["ABC"].exists || keyboard.buttons["ABC"].exists)
        if !save.isHittable { app.swipeUp() }
        XCTAssertTrue(save.isHittable)
        save.tap()
    }

    @MainActor
    func testLegacyProductFitsPortionAtLargestTextSize() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-expcalcSmokeTest", "-expcalcLegacyProduct",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ]
        app.launch()

        let malformed = app.staticTexts["Некорректные значения КБЖУ исключены из итогов"]
        XCTAssertTrue(malformed.waitForExistence(timeout: 8))
        XCTAssertLessThan(malformed.frame.width, app.frame.width)
        let title = "фрикассе из кролика в винном соусе с подливой из гуся"
        let meal = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        let scroll = app.scrollViews.firstMatch
        for _ in 0..<6 where !meal.isHittable || meal.frame.minY > app.frame.midY {
            scroll.swipeUp()
        }
        XCTAssertTrue(meal.isHittable)
        XCTAssertLessThan(meal.frame.minY, app.frame.midY)
        meal.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.2)).tap()

        let name = app.staticTexts[title]
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        XCTAssertGreaterThanOrEqual(name.frame.minX, app.frame.minX)
        XCTAssertLessThanOrEqual(name.frame.maxX, app.frame.maxX)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "лишний текст")).firstMatch.exists)
        XCTAssertTrue(app.buttons["food.close"].isHittable)
        let amount = app.textFields["foodAmount"]
        for _ in 0..<3 where !amount.isHittable { app.swipeUp() }
        XCTAssertTrue(amount.isHittable)
        XCTAssertLessThan(amount.frame.width, app.frame.width)
    }

    @MainActor
    private func assertSearchAboveKeyboard(_ search: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 8))
        expectation(for: NSPredicate { _, _ in
            search.frame.maxY <= keyboard.frame.minY + 2
        }, evaluatedWith: nil)
        waitForExpectations(timeout: 8)
    }
}
