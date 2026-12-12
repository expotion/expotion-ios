import Foundation

struct User: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let email: String
}

struct Product: Codable, Hashable, Identifiable, Sendable {
    let id: String
    var name: String
    var brand: String? = nil
    var barcode: String? = nil
    var caloriesPer100g: Double? = nil
    var proteinPer100g: Double? = nil
    var fatPer100g: Double? = nil
    var carbsPer100g: Double? = nil
    var catalog: Bool? = nil
    var externalSource: String? = nil
    var serving: ProductServing? = nil
    var servings: [ProductServing]? = nil
}

struct ProductServing: Codable, Hashable, Sendable {
    static let customPrefix = "custom:"
    var customName: String? {
        guard key.hasPrefix(Self.customPrefix) else { return nil }
        return String(key.dropFirst(Self.customPrefix.count))
    }

    let key: String
    let quantity: Double
    let grams: Double

    var gramsPerUnit: Double? {
        guard quantity.isFinite, quantity > 0, grams.isFinite, grams > 0 else { return nil }
        let value = grams / quantity
        return value.isFinite && value > 0 ? value : nil
    }
}

struct Entry: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let grams: Double
    let date: String
    var product: Product
    var mealType: MealType? = nil
    var createdAt: String? = nil
}

struct Weight: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let kg: Double
    let date: String
    var time: String? = nil
}

struct Goals: Codable, Hashable, Sendable {
    var cal: Double
    var prot: Double
    var fat: Double
    var carb: Double
    var mode: NutritionGoalMode? = nil

    static let standard = Goals(cal: 2_000, prot: 150, fat: 67, carb: 250)
    var goalMode: NutritionGoalMode { mode ?? .maintain }

    func hasSameTargets(as other: Goals) -> Bool {
        cal == other.cal && prot == other.prot && fat == other.fat && carb == other.carb
            && goalMode == other.goalMode
    }
}

struct GoalSnapshot: Sendable {
    let daily: Goals
    let current: Goals
}

struct ProductDraft: Codable, Sendable {
    var name: String
    var brand: String? = nil
    var barcode: String? = nil
    var caloriesPer100g: Double
    var proteinPer100g: Double
    var fatPer100g: Double
    var carbsPer100g: Double
    var servings: [ProductServing]? = nil
    var copyOf: String? = nil
}

enum ProductLimits {
    static let maxNameLength = 53
    static let maxBrandLength = 32
    static let maxCalories = 900
    static let maxMacro = 100

    static func name(_ value: String) -> String {
        limitedText(value, maximumLength: maxNameLength)
    }

    static func brand(_ value: String?) -> String? {
        guard let value else { return nil }
        let result = limitedText(value, maximumLength: maxBrandLength)
        return result.isEmpty ? nil : result
    }

    static func calories(_ value: Double?) -> Double? { bounded(value, maximum: maxCalories) }

    static func macro(_ value: Double?) -> Double? { bounded(value, maximum: maxMacro) }

    static func validNutrition(calories: Double?, protein: Double?, fat: Double?, carbs: Double?) -> Bool {
        Self.calories(calories) != nil && [protein, fat, carbs].allSatisfy { macro($0) != nil }
    }

    static func limitInput(_ input: String, maximumLength: Int) -> String {
        input.count <= maximumLength ? input : limitedText(input, maximumLength: maximumLength)
    }

    private static func limitedText(_ input: String, maximumLength: Int) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(maximumLength)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func bounded(_ value: Double?, maximum: Int) -> Double? {
        guard let value, value.isFinite, (0...Double(maximum)).contains(value) else { return nil }
        return value
    }
}

struct ProductEstimate: Decodable, Sendable {
    let name: String
    let brand: String?
    let caloriesPer100g: Double
    let proteinPer100g: Double
    let fatPer100g: Double
    let carbsPer100g: Double
    let confidence: String?
    let notes: String?
}

struct Recipe: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
    let finishedWeight: Double
    let product: Product
    let ingredients: [Ingredient]

    struct Ingredient: Decodable, Identifiable, Sendable {
        let id: String
        let product: Product
        let grams: Double
    }
}

struct RecipeDraft: Encodable, Sendable {
    var name: String
    var ingredients: [Ingredient]
    var finishedWeight: Double? = nil

    struct Ingredient: Encodable, Sendable {
        let productId: String
        let grams: Double
    }
}

struct VoiceMeal: Decodable, Sendable {
    let transcript: String
    let items: [VoiceMealItem]
}

struct VoiceMealItem: Decodable, Sendable {
    let name: String
    let grams: Double?
    let cookingMethod: String?
    let quantity: Double?
    let unit: String?
}

enum VoiceMealUnit: String {
    case ml, piece, portion, glass, cup

    var label: String {
        switch self {
        case .ml: "мл"
        case .piece: "шт."
        case .portion: "порц."
        case .glass: "стак."
        case .cup: "чаш."
        }
    }

    func grams(for quantity: Double, in product: Product?) -> Double? {
        guard let product, quantity.isFinite, quantity > 0 else { return nil }
        let keys: Set<String> = switch self {
        case .ml: ["ml", "milliliter", "millilitre"]
        case .piece: ["piece", "each", "whole"]
        case .portion: ["portion", "serving"]
        case .glass: ["glass"]
        case .cup: ["cup"]
        }
        let servings = [product.serving].compactMap { $0 } + (product.servings ?? [])
        let ratios = servings.filter { keys.contains($0.key) }.compactMap(\.gramsPerUnit)
        guard let ratio = ratios.first, ratios.allSatisfy({ $0 == ratio }) else { return nil }
        let grams = ratio * quantity
        return grams.isFinite && grams > 0 && grams <= 100_000 ? grams : nil
    }
}

func mergeProductSearch(recent: [Product], catalog: [Product], query: String) -> [Product] {
    let tokens = normalizedProductSearch(query).split(separator: " ")
    guard !tokens.isEmpty else { return recent }
    let matches = recent.filter { product in
        let searchable = normalizedProductSearch("\(product.name) \(product.brand ?? "")")
        return tokens.allSatisfy { searchable.contains($0) }
    }

    var seenIDs = Set<String>()
    var seenBarcodes = Set<String>()
    var seenSignatures = Set<[String]>()
    return (matches + catalog).filter { product in
        let barcode = product.barcode?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let nutrients = [product.caloriesPer100g, product.proteinPer100g, product.fatPer100g, product.carbsPer100g]
        var signature = [normalizedProductSearch(product.name), normalizedProductSearch(product.brand ?? "")]
            + nutrients.map { amount in
                guard let amount, amount.isFinite else { return "unknown" }
                return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), amount)
            }
        let units = (product.servings ?? []) + [product.serving].compactMap { $0 }
        signature += Set(units.map { "\($0.key):\($0.quantity):\($0.grams)" }).sorted()
        guard !seenIDs.contains(product.id),
              barcode.isEmpty || !seenBarcodes.contains(barcode),
              !seenSignatures.contains(signature) else { return false }
        seenIDs.insert(product.id)
        if !barcode.isEmpty { seenBarcodes.insert(barcode) }
        seenSignatures.insert(signature)
        return true
    }
}

private func normalizedProductSearch(_ text: String) -> String {
    text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

enum APIError: LocalizedError, Equatable, Sendable {
    case invalidRequest
    case invalidResponse
    case noReadyRoute
    case invalidProductNutrition
    case goalsNotSaved
    case failed(status: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .invalidRequest:
            "Проверь введённые данные."
        case .invalidResponse:
            "Ответ сервера не удалось прочитать."
        case .noReadyRoute:
            "Сервер Expotion недоступен. Попробуй ещё раз."
        case .invalidProductNutrition:
            "На 100 г допустимо до \(ProductLimits.maxCalories) ккал и до \(ProductLimits.maxMacro) г каждого из БЖУ."
        case .goalsNotSaved:
            "Сервер не подтвердил новые значения. Попробуй сохранить ещё раз."
        case let .failed(status, message):
            message.isEmpty ? "Сервер вернул ошибку (\(status))." : message
        }
    }
}

struct AuthSession: Codable, Sendable {
    let user: User
    let sessionToken: String
}

struct APIClient: Sendable {
    static let usesProductionRoutes =
        Bundle.main.object(forInfoDictionaryKey: "ExpotionAPIEnvironment") as? String == "production"

    let userID: String?
    private let baseURL: URL
    private let session: URLSession
    let diary: DiaryCache
    private let routes: APIRoutes?
    private(set) var selectedMeal: MealType?

    func forMeal(_ meal: MealType) -> APIClient {
        var client = self
        client.selectedMeal = meal
        return client
    }
    private var bearer: String?
    private var expired: (@Sendable () async -> Void)?
    private static let development = URL(string: "https://1337.expotion.tech")!

    init(
        baseURL: URL? = nil,
        userID: String? = nil,
        session: URLSession = .shared,
        routes: APIRoutes? = nil
    ) {
        self.baseURL = baseURL ?? Self.development
        self.userID = userID
        diary = DiaryCache(userID: userID, environment: baseURL?.absoluteString ?? (Self.usesProductionRoutes ? "production" : "development"))
        self.session = session
        self.routes = routes ?? (baseURL == nil && Self.usesProductionRoutes ? .production : nil)
    }

    func authenticated(_ auth: AuthSession, expired: (@Sendable () async -> Void)? = nil) -> APIClient {
        var client = APIClient(baseURL: baseURL, userID: auth.user.id, session: session, routes: routes)
        client.bearer = auth.sessionToken
        client.expired = expired
        return client
    }

    private func trusted(_ origin: URL) -> Bool {
        #if DEBUG
        if origin.absoluteString == "https://fixture.invalid", session.configuration.protocolClasses?.isEmpty == false {
            return true
        }
        #endif
        return Self.usesProductionRoutes ? APIRoutes.productionOrigins.contains(origin) : origin == Self.development
    }

    func currentUser() async throws -> User {
        let response: UserEnvelope = try await send("auth/session")
        guard response.user.id == userID else { throw APIError.invalidResponse }
        return response.user
    }

    func logout() async throws {
        struct Response: Decodable { let ok: Bool }
        let response: Response = try await send("auth/logout", method: "POST")
        guard response.ok else { throw APIError.invalidResponse }
    }

    func guest(token: String) async throws -> AuthSession {
        let response: AuthSession = try await sendJSON("auth/guest", method: "POST", body: ["guestToken": token])
        guard !response.user.id.isEmpty, !response.sessionToken.isEmpty else { throw APIError.invalidResponse }
        return response
    }

    func requestCode(email: String) async throws -> Int {
        struct Response: Decodable { let ok: Bool; let retryAfter: Int? }
        let response: Response = try await sendJSON("auth/email/request", method: "POST", body: ["email": email])
        guard response.ok else { throw APIError.invalidResponse }
        return max(1, response.retryAfter ?? 60)
    }

    func verify(email: String, code: String, guestToken: String?) async throws -> AuthSession {
        guard code.utf8.count == 6, code.utf8.allSatisfy({ (48...57).contains($0) }) else {
            throw APIError.invalidRequest
        }
        var body = ["email": email, "code": code]
        body["guestToken"] = guestToken
        let response: AuthSession = try await sendJSON("auth/email/verify", method: "POST", body: body)
        guard !response.user.id.isEmpty, !response.user.email.isEmpty, !response.sessionToken.isEmpty else {
            throw APIError.invalidResponse
        }
        return response
    }

    func entries(date: String) async throws -> [Entry] {
        try await diary.entries(date) { [self] in
            #if DEBUG
            if baseURL.host == "fixture.invalid", ProcessInfo.processInfo.arguments.contains("-slowDiaryFixture") {
                try await Task.sleep(for: .seconds(7))
            }
            #endif
            let result: EntriesEnvelope = try await send("entries", query: [.init(name: "date", value: date)])
            return try await diary.resolve(result.entries, supportsMealTypes: result.supportsMealTypes == true)
        }
    }

    func entries(from: String, to: String) async throws -> [Entry] {
        let result: EntriesEnvelope = try await send("entries", query: [
            .init(name: "dateFrom", value: from), .init(name: "dateTo", value: to),
        ])
        return try await diary.resolve(result.entries, supportsMealTypes: result.supportsMealTypes == true)
    }

    func addEntry(productID: String, grams: Double, date: String) async throws -> Entry {
        guard grams.isFinite, grams > 0, !productID.hasPrefix("catalog:") else {
            throw APIError.invalidRequest
        }
        let meal = selectedMeal ?? MealType.inferred(at: .now)
        let result: EntryEnvelope = try await sendJSON(
            "entries", method: "POST",
            body: NewEntry(productId: productID, grams: grams, date: date, mealType: meal)
        )
        return await diary.record(result.entry, assigned: meal)
    }

    func moveEntry(_ entry: Entry, to meal: MealType) async throws -> Entry {
        // A cold start can show cached rows before the first GET confirms server support.
        if await diary.supportsMealTypes == nil {
            _ = try await entries(date: entry.date)
        }
        guard await diary.supportsMealTypes == true else {
            return try await diary.moveLocally(entry, to: meal)
        }
        let result: EntryEnvelope = try await sendJSON(
            "entries", method: "PATCH", body: ["id": entry.id, "mealType": meal.rawValue]
        )
        guard result.entry.id == entry.id, result.entry.mealType == meal else {
            throw APIError.invalidResponse
        }
        return await diary.record(result.entry)
    }

    func updateEntry(id: String, grams: Double, productID: String? = nil, mealType: MealType? = nil) async throws -> Entry {
        guard grams.isFinite, grams > 0, productID?.hasPrefix("catalog:") != true else {
            throw APIError.invalidRequest
        }
        let result: EntryEnvelope = try await sendJSON(
            "entries", method: "PATCH", body: EntryEdit(id: id, grams: grams, productId: productID, mealType: mealType)
        )
        guard result.entry.id == id,
              productID == nil || result.entry.product.id == productID else {
            throw APIError.invalidResponse
        }
        return await diary.record(result.entry, assigned: mealType)
    }

    func deleteEntry(id: String, date: String) async throws {
        try await delete("entries", id: id)
        await diary.change(date, id: id, entry: nil)
    }

    func searchProducts(query: String, limit: Int = 50) async throws -> [Product] {
        let result: ProductsEnvelope = try await send("products", query: [
            .init(name: "search", value: query), .init(name: "limit", value: String(limit)),
        ])
        return await diary.resolveServings(result.products)
    }

    func createProduct(_ draft: ProductDraft) async throws -> Product {
        var normalized = draft
        if draft.copyOf != nil { normalized.barcode = nil }
        if let options = draft.servings {
            guard options.count <= 15, Set(options.map(\.key)).count == options.count,
                  options.allSatisfy({ option in
                      guard let ratio = option.gramsPerUnit else { return false }
                      return !option.key.isEmpty && option.quantity <= 100_000 && option.grams <= 100_000 && ratio <= 100_000
                  }) else { throw APIError.invalidRequest }
        }
        normalized.name = ProductLimits.name(draft.name)
        normalized.brand = ProductLimits.brand(draft.brand)
        guard !normalized.name.isEmpty else { throw APIError.invalidRequest }
        guard ProductLimits.validNutrition(
            calories: draft.caloriesPer100g, protein: draft.proteinPer100g,
            fat: draft.fatPer100g, carbs: draft.carbsPer100g
        ) else { throw APIError.invalidProductNutrition }
        let result: ProductEnvelope
        do {
            result = try await sendJSON("products", method: "POST", body: normalized)
        } catch APIError.failed(status: 400, message: "Проверьте типы, количество и вес порций")
            where normalized.servings?.contains(where: { $0.customName != nil }) == true {
            // Preset-only servers reject custom keys before writing. Keep those units on device.
            var legacy = normalized
            legacy.servings = normalized.servings?.filter { $0.customName == nil }
            result = try await sendJSON("products", method: "POST", body: legacy)
        }
        guard result.product.id != draft.copyOf else { throw APIError.invalidResponse }
        return await diary.recordServings(result.product, requested: normalized.servings)
    }

    func resolveBarcode(_ barcode: String) async throws -> Product? {
        do {
            let result: ProductEnvelope = try await sendJSON(
                "products/barcode", method: "POST", body: ["barcode": barcode]
            )
            return await diary.resolveServings([result.product]).first
        } catch APIError.failed(status: 404, message: _) {
            return nil
        }
    }

    func productServingDetails(id: String) async throws -> Product {
        let result: ProductEnvelope = try await sendJSON("yazio", method: "POST", body: ["id": id])
        guard result.product.id == id else { throw APIError.invalidResponse }
        return result.product
    }

    func weights(timed: Bool = false) async throws -> [Weight] {
        let result: WeightsEnvelope = try await send("weights", query: timed ? [.init(name: "timed", value: "1")] : [])
        return result.weights
    }

    func saveWeight(kg: Double, date: String, time: String? = nil) async throws -> Weight {
        guard kg.isFinite, kg > 0 else { throw APIError.invalidRequest }
        let result: WeightEnvelope = try await sendJSON(
            "weights", method: time == nil ? "POST" : "PUT", body: NewWeight(kg: kg, date: date, time: time)
        )
        guard result.weight.date == date, result.weight.time == time else { throw APIError.invalidResponse }
        return result.weight
    }

    func deleteWeight(id: String) async throws {
        try await delete("weights", id: id)
    }

    func goals(date: String) async throws -> GoalSnapshot {
        try await diary.goals(date) { [self] in
            let result: GoalsEnvelope = try await send("goals", query: [
                .init(name: "date", value: date),
                .init(name: "timeZone", value: TimeZone.autoupdatingCurrent.identifier),
            ])
            return GoalSnapshot(daily: result.goals, current: result.currentGoals ?? result.goals)
        }
    }

    func saveGoals(_ goals: Goals) async throws -> Goals {
        let update = GoalUpdate(
            cal: goals.cal, prot: goals.prot, fat: goals.fat, carb: goals.carb,
            mode: goals.mode,
            timeZone: TimeZone.autoupdatingCurrent.identifier
        )
        let result: GoalsEnvelope = try await sendJSON("goals", method: "PUT", body: update)
        guard result.goals.hasSameTargets(as: goals) else { throw APIError.goalsNotSaved }
        await diary.savedGoals(result.goals, today: DiaryDay.key(.now))
        return result.goals
    }

    func routineDays(from: String, to: String) async throws -> [RoutineDay] {
        let result: RoutineDaysEnvelope = try await send("routines", query: [
            .init(name: "from", value: from), .init(name: "to", value: to),
        ])
        return result.days
    }

    func createRoutine(
        title: String, date: String, recurrence: RoutineRecurrence, weekdays: [Int]? = nil
    ) async throws -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw APIError.invalidRequest }
        let result: RoutineIDEnvelope = try await sendJSON(
            "routines", method: "POST",
            body: RoutineDraft(title: title, date: date, recurrence: recurrence, weekdays: weekdays)
        )
        return result.id
    }

    func setRoutineCompletion(id: String, date: String, completed: Bool) async throws {
        let completion = RoutineCompletion(id: id, date: date, completed: completed)
        _ = try await responseData(
            "routines/completion", method: "PUT", contentType: "application/json",
            body: JSONEncoder().encode(completion)
        )
    }

    func renameRoutine(id: String, title: String) async throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw APIError.invalidRequest }
        _ = try await responseData(
            "routines", method: "PATCH", contentType: "application/json",
            body: JSONEncoder().encode(RoutineRename(id: id, title: title))
        )
    }

    func archiveRoutine(id: String, date: String) async throws {
        _ = try await responseData("routines", method: "DELETE", query: [
            .init(name: "id", value: id), .init(name: "date", value: date),
        ])
    }

    func recipes() async throws -> [Recipe] {
        let result: RecipesEnvelope = try await send("recipes")
        return result.recipes
    }

    func createRecipe(_ draft: RecipeDraft) async throws -> Recipe {
        var normalized = draft
        normalized.name = ProductLimits.name(draft.name)
        guard normalized.name.count >= 2 else { throw APIError.invalidRequest }
        let result: RecipeEnvelope = try await sendJSON("recipes", method: "POST", body: normalized)
        return result.recipe
    }

    func estimateProduct(name: String, brand: String? = nil) async throws -> ProductEstimate {
        let name = ProductLimits.name(name)
        guard name.count >= 2 else { throw APIError.invalidRequest }
        let result: ProductEstimate = try await sendJSON(
            "ai-product", method: "POST", body: ["name": name, "brand": ProductLimits.brand(brand) ?? ""]
        )
        guard ProductLimits.validNutrition(
            calories: result.caloriesPer100g, protein: result.proteinPer100g,
            fat: result.fatPer100g, carbs: result.carbsPer100g
        ) else { throw APIError.invalidProductNutrition }
        return result
    }

    struct TypedMeal: Decodable, Sendable {
        struct Item: Decodable, Sendable {
            let name: String
            let grams: Double?
            let cookingMethod: String?
        }
        let items: [Item]
    }

    func parseMealText(_ text: String) async throws -> TypedMeal {
        struct Draft: Encodable {
            let transcript: String
            let partial: Bool
        }
        return try await send(
            "voice-meal", method: "POST", contentType: "application/json",
            body: JSONEncoder().encode(Draft(transcript: text, partial: false)),
            timeout: 30
        )
    }

    func parseVoiceMeal(transcript: String, partial: Bool) async throws -> VoiceMeal {
        let transcript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !transcript.isEmpty else { throw APIError.invalidRequest }
        struct Draft: Encodable {
            let transcript: String
            let partial: Bool
        }
        return try await send(
            "voice-meal", method: "POST", contentType: "application/json",
            body: JSONEncoder().encode(Draft(transcript: transcript, partial: partial)),
            timeout: partial ? 12 : 30
        )
    }

    func parseVoiceMeal(
        audio: Data, filename: String = "meal.m4a", mimeType: String = "audio/mp4"
    ) async throws -> VoiceMeal {
        guard !audio.isEmpty else { throw APIError.invalidRequest }
        guard audio.count <= 15 * 1_024 * 1_024 else {
            throw APIError.failed(status: 413, message: "Размер аудио превышает 15 МБ.")
        }
        let invalidHeaderCharacters = CharacterSet.newlines.union(CharacterSet(charactersIn: "\""))
        guard filename.rangeOfCharacter(from: invalidHeaderCharacters) == nil,
              mimeType.rangeOfCharacter(from: invalidHeaderCharacters) == nil else {
            throw APIError.invalidRequest
        }
        let boundary = UUID().uuidString
        var body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"audio\"; filename=\"\(filename)\"\r\nContent-Type: \(mimeType)\r\n\r\n".utf8)
        body.append(audio)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return try await send(
            "voice-meal", method: "POST", contentType: "multipart/form-data; boundary=\(boundary)",
            body: body, timeout: 150
        )
    }

    private func delete(_ path: String, id: String) async throws {
        let response: SuccessEnvelope = try await send(
            path, method: "DELETE", query: [.init(name: "id", value: id)]
        )
        guard response.success else { throw APIError.invalidResponse }
    }

    private func sendJSON<Response: Decodable>(
        _ path: String, method: String, body: some Encodable
    ) async throws -> Response {
        try await send(path, method: method, contentType: "application/json", body: JSONEncoder().encode(body))
    }

    private func send<Response: Decodable>(
        _ path: String,
        method: String = "GET",
        query: [URLQueryItem] = [],
        contentType: String? = nil,
        body: Data? = nil,
        timeout: TimeInterval = 60
    ) async throws -> Response {
        let data = try await responseData(
            path, method: method, query: query, contentType: contentType, body: body, timeout: timeout
        )
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw APIError.invalidResponse
        }
    }

    private func responseData(
        _ path: String,
        method: String,
        query: [URLQueryItem] = [],
        contentType: String? = nil,
        body: Data? = nil,
        timeout: TimeInterval = 60
    ) async throws -> Data {
        let requestTimeout = method == "GET" ? min(timeout, 5) : timeout
        @Sendable func request(_ origin: URL) async throws -> Data {
            try await performData(path, origin: origin, method: method, query: query,
                                  contentType: contentType, body: body, timeout: requestTimeout)
        }
        guard let routes else { return try await request(baseURL) }
        let first = try await routes.origin()
        if method == "GET" {
            return try await read(routes: routes, first: first, request: request)
        }
        // A write may have reached the server even when its response was lost.
        do {
            return try await request(first)
        } catch {
            if APIRoutes.shouldSwitch(after: error), !Task.isCancelled { await routes.failed(first) }
            throw error
        }
    }

    private func read(
        routes: APIRoutes, first: URL,
        request: @escaping @Sendable (URL) async throws -> Data
    ) async throws -> Data {
        enum Event: Sendable {
            case slow
            case success(URL, Data)
            case failed(URL, Error)
            case noAlternative
        }
        @Sendable func attempt(_ origin: URL) async -> Event {
            do { return .success(origin, try await request(origin)) }
            catch { return .failed(origin, error) }
        }

        return try await withThrowingTaskGroup(of: Event.self) { group in
            defer { group.cancelAll() }
            group.addTask { await attempt(first) }
            group.addTask {
                try await Task.sleep(for: .milliseconds(800))
                return .slow
            }
            var startedBackup = false
            var backupUnavailable = false
            var failure: Error?
            while let event = try await group.next() {
                try Task.checkCancellation()
                switch event {
                case let .success(origin, data):
                    group.cancelAll()
                    if origin != first { await routes.prefer(origin) }
                    return data
                case let .failed(origin, error):
                    guard APIRoutes.shouldSwitch(after: error) else { throw error }
                    await routes.failed(origin)
                    if let failure { throw failure }
                    if backupUnavailable { throw error }
                    failure = error
                case .noAlternative:
                    if let failure { throw failure }
                    backupUnavailable = true
                case .slow:
                    break
                }
                if !startedBackup {
                    startedBackup = true
                    group.addTask {
                        guard let second = try? await routes.origin(excluding: first) else {
                            return .noAlternative
                        }
                        return await attempt(second)
                    }
                }
            }
            throw APIError.noReadyRoute
        }
    }

    private func performData(
        _ path: String, origin: URL, method: String, query: [URLQueryItem],
        contentType: String?, body: Data?, timeout: TimeInterval
    ) async throws -> Data {
        let endpoint = origin.appendingPathComponent("api").appendingPathComponent(path)
        guard var address = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw APIError.invalidRequest
        }
        if !query.isEmpty { address.queryItems = query }
        guard let url = address.url else { throw APIError.invalidRequest }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        let isAuth = path.hasPrefix("auth/")
        if bearer != nil || isAuth {
            guard trusted(origin) else { throw APIError.invalidRequest }
            request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        }
        if let bearer, path != "auth/email/request", path != "auth/guest" {
            request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
        }
        if routes != nil || isAuth || bearer != nil { request.httpShouldHandleCookies = false }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !isAuth { request.setValue(userID, forHTTPHeaderField: "x-user-id") }
        if let contentType { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        request.httpBody = body

        try Task.checkCancellation()
        let delegate = routes == nil && !isAuth && bearer == nil ? nil : APIRequestRedirectDelegate.shared
        let (data, response) = try await session.data(for: request, delegate: delegate)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401, !isAuth { await expired?() }
            let failure = try? JSONDecoder().decode(ErrorEnvelope.self, from: data)
            if isAuth && http.statusCode == 426 {
                throw APIError.failed(status: 426, message: "Обновите Expotion, чтобы войти по коду из письма.")
            }
            if isAuth && http.statusCode == 429 { throw EmailRateLimit(seconds: max(1, failure?.retryAfter ?? 60)) }
            let message = failure?.error ?? ""
            throw APIError.failed(status: http.statusCode, message: message)
        }
        return data
    }
}

private struct NewEntry: Encodable { let productId: String; let grams: Double; let date: String; let mealType: MealType }
private struct EntryEdit: Encodable { let id: String; let grams: Double; let productId: String?; let mealType: MealType? }
private struct NewWeight: Encodable { let kg: Double; let date: String; let time: String? }
private struct RoutineDaysEnvelope: Decodable { let days: [RoutineDay] }
private struct RoutineIDEnvelope: Decodable { let id: String }
struct EmailRateLimit: Error { let seconds: Int }
private struct ErrorEnvelope: Decodable { let error: String; let retryAfter: Int? }
private struct SuccessEnvelope: Decodable { let success: Bool }
private struct UserEnvelope: Decodable { let user: User }
private struct EntriesEnvelope: Decodable { let entries: [Entry]; let supportsMealTypes: Bool? }
private struct EntryEnvelope: Decodable { let entry: Entry }
private struct ProductsEnvelope: Decodable { let products: [Product] }
private struct ProductEnvelope: Decodable { let product: Product }
private struct WeightsEnvelope: Decodable { let weights: [Weight] }
private struct WeightEnvelope: Decodable { let weight: Weight }
private struct GoalsEnvelope: Decodable {
    let goals: Goals
    let currentGoals: Goals?
}
private struct GoalUpdate: Encodable {
    let cal: Double
    let prot: Double
    let fat: Double
    let carb: Double
    let mode: NutritionGoalMode?
    let timeZone: String
}
private struct RecipesEnvelope: Decodable { let recipes: [Recipe] }
private struct RecipeEnvelope: Decodable { let recipe: Recipe }
