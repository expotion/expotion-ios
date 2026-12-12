import Foundation

/// Transition point for existing views, sync workers and deep links.
/// New features can request one repository without taking the entire app client.
struct APIClient: Sendable {
    static let usesProductionRoutes = HTTPSession.usesProductionRoutes
    static let development = HTTPSession.development

    private var context: RepositoryContext
    var userID: String? { context.session.userID }
    var cacheEnvironment: String { context.session.cacheEnvironment }
    var managedConnection: Bool { context.session.managedConnection }
    var replaying: Bool { context.replaying }
    var diary: DiaryCache { context.diary }
    private(set) var selectedMeal: MealType?

    init(
        baseURL: URL? = nil,
        userID: String? = nil,
        session: URLSession = .shared,
        routes: APIRoutes? = nil
    ) {
        let session = HTTPSession(baseURL: baseURL, userID: userID, session: session, routes: routes)
        self.init(context: RepositoryContext(session: session))
    }

    init(context: RepositoryContext) {
        self.context = context
    }

    func authenticated(_ auth: AuthSession, expired: (@Sendable () async -> Void)? = nil) -> APIClient {
        let identity = context.session.authenticated(auth, expired: expired)
        return APIClient(context: RepositoryContext(session: identity))
    }

    var onlineOnly: APIClient {
        var client = self
        client.context.replaying = true
        return client
    }

    func forMeal(_ meal: MealType) -> APIClient {
        var client = self
        client.selectedMeal = meal
        return client
    }

    var authRepository: AuthRepository { AuthRepository(http: context.http, userID: userID) }
    var diaryRepository: DiaryRepository { DiaryRepository(context: context) }
    var productRepository: ProductRepository { ProductRepository(context: context) }
    var weightRepository: WeightRepository { WeightRepository(context: context) }
    var goalsRepository: GoalsRepository { GoalsRepository(context: context) }
    var routineRepository: RoutineRepository { RoutineRepository(context: context) }
    var recipeRepository: RecipeRepository { RecipeRepository(context: context) }
    var voiceRemote: VoiceMealRemote { VoiceMealRemote(http: context.http) }
    var metricRemote: MetricRemote { MetricRemote(http: context.http) }
}

extension APIClient {
    func currentUser() async throws -> User {
        try await authRepository.currentUser()
    }

    func logout() async throws {
        try await authRepository.logout()
    }

    func guest(token: String) async throws -> AuthSession {
        try await authRepository.guest(token: token)
    }

    func requestCode(email: String) async throws -> Int {
        try await authRepository.requestCode(email: email)
    }

    func verify(email: String, code: String, guestToken: String?) async throws -> AuthSession {
        try await authRepository.verify(email: email, code: code, guestToken: guestToken)
    }
}

extension APIClient {
    func entries(date: String) async throws -> [Entry] {
        try await diaryRepository.entries(date: date)
    }

    func entries(from: String, to: String) async throws -> [Entry] {
        try await diaryRepository.entries(from: from, to: to)
    }

    func addEntry(productID: String, grams: Double, date: String) async throws -> Entry {
        try await diaryRepository.addEntry(
            productID: productID, grams: grams, date: date, meal: selectedMeal ?? MealType.inferred(at: .now)
        )
    }

    func moveEntry(_ entry: Entry, to meal: MealType) async throws -> Entry {
        try await diaryRepository.moveEntry(entry, to: meal)
    }

    func updateEntry(id: String, grams: Double, productID: String? = nil, mealType: MealType? = nil) async throws -> Entry {
        try await diaryRepository.updateEntry(id: id, grams: grams, productID: productID, mealType: mealType)
    }

    func deleteEntry(id: String, date: String) async throws {
        try await diaryRepository.deleteEntry(id: id, date: date)
    }
}

extension APIClient {
    func searchProducts(query: String, limit: Int = ProductRepository.pageSize) async throws -> [Product] {
        try await productRepository.searchProducts(query: query, limit: limit)
    }

    func createProduct(_ draft: ProductDraft) async throws -> Product {
        try await productRepository.createProduct(draft)
    }

    func resolveBarcode(_ barcode: String) async throws -> Product? {
        try await productRepository.resolveBarcode(barcode)
    }

    func productServingDetails(id: String) async throws -> Product {
        try await productRepository.productServingDetails(id: id)
    }

    func estimateProduct(name: String, brand: String? = nil) async throws -> ProductEstimate {
        try await productRepository.estimateProduct(name: name, brand: brand)
    }
}

extension APIClient {
    func weights(timed: Bool = false) async throws -> [Weight] {
        try await weightRepository.weights(timed: timed)
    }

    func saveWeight(kg: Double, date: String, time: String? = nil) async throws -> Weight {
        try await weightRepository.saveWeight(kg: kg, date: date, time: time)
    }

    func deleteWeight(id: String) async throws {
        try await weightRepository.deleteWeight(id: id)
    }
}

extension APIClient {
    func goals(date: String) async throws -> GoalSnapshot {
        try await goalsRepository.goals(date: date)
    }

    func saveGoals(_ goals: Goals) async throws -> Goals {
        try await goalsRepository.saveGoals(goals)
    }
}

extension APIClient {
    func remoteRoutineDays(from: String, to: String) async throws -> [RoutineDay] {
        try await routineRepository.remoteRoutineDays(from: from, to: to)
    }

    func routineDays(from: String, to: String) async throws -> [RoutineDay] {
        try await routineRepository.routineDays(from: from, to: to)
    }

    func createRoutine(
        title: String, date: String, recurrence: RoutineRecurrence, weekdays: [Int]? = nil
    ) async throws -> String {
        try await routineRepository.createRoutine(
            title: title, date: date, recurrence: recurrence, weekdays: weekdays
        )
    }

    func setRoutineCompletion(id: String, date: String, completed: Bool, timeout: TimeInterval = HTTPPolicy.requestTimeout) async throws {
        try await routineRepository.setRoutineCompletion(
            id: id, date: date, completed: completed, timeout: timeout
        )
    }

    func renameRoutine(id: String, title: String) async throws {
        try await routineRepository.renameRoutine(id: id, title: title)
    }

    func archiveRoutine(id: String, date: String) async throws {
        try await routineRepository.archiveRoutine(id: id, date: date)
    }
}

extension APIClient {
    func sendMetric(_ change: MetricChange, timeout: TimeInterval) async throws -> MetricChange {
        try await metricRemote.sendMetric(change, timeout: timeout)
    }
}

extension APIClient {
    func recipes() async throws -> [Recipe] {
        try await recipeRepository.recipes()
    }

    func createRecipe(_ draft: RecipeDraft) async throws -> Recipe {
        try await recipeRepository.createRecipe(draft)
    }
}

extension APIClient {
    func parseVoiceMeal(transcript: String, partial: Bool) async throws -> VoiceMeal {
        try await voiceRemote.parseVoiceMeal(transcript: transcript, partial: partial)
    }

    func parseVoiceMeal(
        audio: Data, filename: String = "meal.m4a", mimeType: String = "audio/mp4"
    ) async throws -> VoiceMeal {
        try await voiceRemote.parseVoiceMeal(audio: audio, filename: filename, mimeType: mimeType)
    }
}
