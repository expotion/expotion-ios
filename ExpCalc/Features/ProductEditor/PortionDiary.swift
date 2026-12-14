import Foundation

struct PortionDiary {
    let api: APIClient
    let day: String
    var excludedEntryID: String? = nil
    var snapshot: FoodDiarySnapshot? = nil
    var pending: [MealBasket.Item] = []

    func entries() async throws -> [Entry] {
        if let entries = snapshot?.entries { return entries }
        return try await api.diaryRepository.entries(date: day)
    }

    func goals() async throws -> Goals {
        if let goals = snapshot?.goals { return goals }
        return try await api.goalsRepository.goals(date: day).daily
    }

    func details(for product: Product) async -> Product? {
        guard product.externalSource == "yazio", product.servings?.isEmpty != false else { return nil }
        return try? await api.productRepository.productServingDetails(id: product.id)
    }

    func add(_ product: Product, grams: Double, meal: MealType) async throws {
        _ = try await api.diaryRepository.addEntry(productID: product.id, grams: grams, date: day, meal: meal)
        await RemoteFeatures.shared.reportFoodInput(.manual)
    }

    func update(_ entry: Entry, product: Product, grams: Double, meal: MealType) async throws {
        let productID = product.id == entry.product.id ? nil : product.id
        _ = try await api.diaryRepository.updateEntry(id: entry.id, grams: grams, productID: productID, mealType: meal)
    }

    func remove(_ entry: Entry) async throws {
        try await api.diaryRepository.deleteEntry(id: entry.id, date: entry.date)
    }
}
