import XCTest

@MainActor
final class LargeProductTests: LargeTextCase {
    func testCreateProductAndUseCustomServing() {
        let app = launchLarge(expert: true)
        tap(app.buttons["tracker.menu"], in: app)
        tap(app.buttons["Создать продукт"], in: app)
        let name = app.descendants(matching: .any)["newProduct.name"].firstMatch
        tap(name, in: app)
        name.typeText("Greek yogurt with strawberry")
        XCTAssertTrue(app.buttons["newProduct.close"].isHittable)
        capture(app, "ProductName")

        for label in ["Белки, г", "Жиры, г", "Углеводы, г"] {
            let field = app.textFields[label]
            tap(field, in: app)
            field.typeText("5")
        }
        reveal(app.staticTexts["Рассчитано автоматически: Калории"], in: app)
        capture(app, "ProductNutrition")

        tap(app.buttons["newProduct.addServing"], in: app)
        tap(app.buttons["Своё название порции"].firstMatch, in: app)
        let serving = app.descendants(matching: .any)["newProduct.servingName"].firstMatch
        tap(serving, in: app)
        serving.typeText("Cup")
        let grams = app.textFields["newProduct.customWeight"]
        tap(grams, in: app)
        grams.typeText("75")
        capture(app, "CustomServing")
        let create = app.buttons["saveNewProduct"]
        reveal(create, in: app)
        XCTAssertTrue(create.isEnabled)
        create.tap()

        let snack = app.buttons["food.meal.snack"]
        tap(snack, in: app)
        XCTAssertTrue(snack.isSelected)
        let amount = app.textFields["foodAmount"]
        tap(amount, in: app)
        amount.typeText("150")
        tap(app.buttons["food.serving"], in: app)
        let cup = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Cup", "75")).firstMatch
        tap(cup, in: app)
        XCTAssertEqual(amount.value as? String, "2")
        capture(app, "ServingConversion")
        tap(app.buttons["saveFoodAmount"], in: app)
        XCTAssertTrue(amount.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.buttons["tracker.menu"].waitForExistence(timeout: 5))
        let entry = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Greek yogurt", "150")).firstMatch
        reveal(entry, in: app)
    }

    func testPrepareDishWithIngredientAndCookedWeight() {
        let app = launchLarge(expert: true)
        tap(app.buttons["tracker.menu"], in: app)
        tap(app.buttons["Создать блюдо"], in: app)
        let name = app.descendants(matching: .any)["recipe.name"].firstMatch
        tap(name, in: app)
        name.typeText("Buckwheat porridge")
        capture(app, "RecipeName")
        tap(app.buttons["Найти продукт"], in: app)
        let search = app.textFields["ingredient.foodSearch"]
        tap(search, in: app)
        search.typeText("grech 125")
        tap(app.buttons["food.result.buckwheat"].firstMatch, in: app)
        let inline = app.textFields["food.quick.amount"].firstMatch
        reveal(inline, in: app)
        XCTAssertEqual(inline.value as? String, "125")
        capture(app, "RecipeIngredient")
        tap(app.buttons["Редактировать порцию"].firstMatch, in: app)
        let grams = app.textFields["foodAmount"]
        reveal(grams, in: app)
        XCTAssertEqual(grams.value as? String, "125")
        capture(app, "IngredientPortion")
        tap(app.buttons["saveFoodAmount"], in: app)
        XCTAssertTrue(grams.waitForNonExistence(timeout: 6))
        let cooked = app.textFields["Вес готового блюда"]
        tap(cooked, in: app)
        cooked.typeText("250")
        XCTAssertEqual(cooked.value as? String, "250")
        capture(app, "RecipeCookedWeight")
        reveal(app.staticTexts["Всё блюдо"], in: app)
        capture(app, "RecipeTotals")
        reveal(app.staticTexts["На 100 г"], in: app)
        capture(app, "RecipePer100g")

        // The smoke fixture supports PATCH for an existing dish, but has no POST /api/recipes.
        let create = app.buttons["recipe.save"]
        reveal(create, in: app)
        XCTAssertTrue(create.isEnabled)
        XCTAssertTrue(app.buttons["recipe.close"].isHittable)
        capture(app, "RecipeCreateAction")
        tap(app.buttons["recipe.close"], in: app)
        XCTAssertTrue(create.waitForNonExistence(timeout: 5))
    }

    func testEditOwnDishAndKeepEnteredPortion() throws {
        let app = launchLarge(["-recipeOwnershipFixture"])
        tap(app.buttons["meal.add.breakfast"], in: app)
        tap(app.buttons["food.onlyMine"], in: app)
        tap(app.buttons["Мои"].firstMatch, in: app)
        tap(app.buttons["food.result.mine"], in: app)
        let amount = app.textFields["foodAmount"]
        tap(amount, in: app)
        amount.typeText("150")
        tap(app.buttons["recipe.mine"], in: app)
        let name = app.descendants(matching: .any)["recipe.name"].firstMatch
        tap(name, in: app)
        XCTAssertEqual(name.value as? String, "Гречка с молоком")
        name.typeText("2")
        let updatedName = try XCTUnwrap(name.value as? String)
        XCTAssertTrue(updatedName.contains("2"))
        capture(app, "RecipeEdit")
        let ingredient = app.textFields["food.quick.amount"].firstMatch
        reveal(ingredient, in: app)
        XCTAssertEqual(ingredient.value as? String, "150")
        reveal(app.buttons["Заменить продукт"].firstMatch, in: app)
        capture(app, "RecipeIngredientActions")
        reveal(app.textFields["Вес готового блюда"], in: app)
        reveal(app.staticTexts["Всё блюдо"], in: app)
        reveal(app.staticTexts["На 100 г"], in: app)
        tap(app.buttons["recipe.save"], in: app)
        XCTAssertTrue(name.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts[updatedName].firstMatch.waitForExistence(timeout: 6))
        reveal(amount, in: app)
        XCTAssertEqual(amount.value as? String, "150")
        capture(app, "RecipeUpdatedPortion")
    }
}
