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

struct Recipe: Codable, Identifiable, Sendable {
    let id: String
    let name: String
    let finishedWeight: Double
    let product: Product
    let ingredients: [Ingredient]

    struct Ingredient: Codable, Identifiable, Sendable {
        let id: String
        let product: Product
        let grams: Double
    }
}

struct RecipeDraft: Codable, Sendable {
    var name: String
    var ingredients: [Ingredient]
    var finishedWeight: Double? = nil

    struct Ingredient: Codable, Sendable {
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
    let cacheEnvironment: String
    private let routes: APIRoutes?
    private(set) var selectedMeal: MealType?

    func forMeal(_ meal: MealType) -> APIClient {
        var client = self
        client.selectedMeal = meal
        return client
    }
    var managedConnection: Bool {
        #if DEBUG
        if baseURL.host == "fixture.invalid" && ProcessInfo.processInfo.arguments.contains("-offlineDiaryFixture") { return true }
        #endif
        guard cacheEnvironment == "development" || cacheEnvironment == "production" else { return false }
        if let routes { return routes === APIRoutes.production }
        return true
    }
    private(set) var replaying = false
    var onlineOnly: APIClient {
        var client = self
        client.replaying = true
        return client
    }

    private func localFallback<T>(_ remote: () async throws -> T, local: () async throws -> T) async throws -> T {
        guard !replaying, userID != nil else { return try await remote() }
        if await OfflineStore.shared.isOffline(api: self) { return try await local() }
        do { return try await remote() }
        catch {
            // Only enqueue writes that could not reach a server.
            guard managedConnection, !Task.isCancelled,
                  (error as? APIError) == .noReadyRoute ||
                    [URLError.Code.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed].contains((error as? URLError)?.code ?? .unknown)
            else { throw error }
            return try await local()
        }
    }

    private var bearer: String?
    private var expired: (@Sendable () async -> Void)?
    static let development = URL(string: "https://1337.expotion.tech")!

    init(
        baseURL: URL? = nil,
        userID: String? = nil,
        session: URLSession = .shared,
        routes: APIRoutes? = nil
    ) {
        self.baseURL = baseURL ?? Self.development
        self.userID = userID
        cacheEnvironment = baseURL?.absoluteString ?? (Self.usesProductionRoutes ? "production" : "development")
        diary = DiaryCache(userID: userID, environment: cacheEnvironment)
        self.session = session
        self.routes = routes ?? (baseURL == nil && Self.usesProductionRoutes ? .production : nil)
    }

    func authenticated(_ auth: AuthSession, expired: (@Sendable () async -> Void)? = nil) -> APIClient {
        var client = APIClient(baseURL: cacheEnvironment == baseURL.absoluteString ? baseURL : nil, userID: auth.user.id, session: session, routes: routes)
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
        if replaying {
            let result: EntriesEnvelope = try await send("entries", query: [.init(name: "date", value: date)])
            return result.entries
        }
        return try await diary.entries(date) { [self] in
            #if DEBUG
            if baseURL.host == "fixture.invalid", ProcessInfo.processInfo.arguments.contains("-slowDiaryFixture") {
                try await Task.sleep(for: .seconds(7))
            }
            #endif
            let rows: [Entry]
            do {
                if await OfflineStore.shared.isOffline(api: self) { throw APIError.noReadyRoute }
                let result: EntriesEnvelope = try await send("entries", query: [.init(name: "date", value: date)])
                rows = try await diary.resolve(result.entries, supportsMealTypes: result.supportsMealTypes == true)
                await LocalCatalog.shared.storeEntries(rows, api: self)
            } catch {
                guard managedConnection, ConnectionRegion.needsCheck(error) else { throw error }
                rows = await diary.cachedEntries(date) ?? []
            }
            return try await OfflineStore.shared.merged(rows, from: date, to: date, api: self)
        }
    }

    func entries(from: String, to: String) async throws -> [Entry] {
        let result: EntriesEnvelope = try await send("entries", query: [
            .init(name: "dateFrom", value: from), .init(name: "dateTo", value: to),
        ])
        let rows = try await diary.resolve(result.entries, supportsMealTypes: result.supportsMealTypes == true)
        await LocalCatalog.shared.storeEntries(rows, api: self)
        return try await OfflineStore.shared.merged(rows, from: from, to: to, api: self)
    }

    func addEntry(productID: String, grams: Double, date: String) async throws -> Entry {
        guard grams.isFinite, grams > 0, !productID.hasPrefix("catalog:") else {
            throw APIError.invalidRequest
        }
        let meal = selectedMeal ?? MealType.inferred(at: .now)
        if !replaying, productID.hasPrefix("offline") { return try await OfflineStore.shared.insert(productID: productID, grams: grams, date: date, meal: meal, api: self) }
        return try await localFallback {
            let result: EntryEnvelope = try await sendJSON(
                "entries", method: "POST",
                body: NewEntry(productId: productID, grams: grams, date: date, mealType: meal)
            )
            let entry = await diary.record(result.entry, assigned: meal)
            await LocalCatalog.shared.storeEntries([entry], api: self)
            return entry
        } local: {
            try await OfflineStore.shared.insert(productID: productID, grams: grams, date: date, meal: meal, api: self)
        }
    }

    func moveEntry(_ entry: Entry, to meal: MealType) async throws -> Entry {
        if !replaying, entry.id.hasPrefix("offline:") { return try await OfflineStore.shared.edit(id: entry.id, grams: entry.grams, productID: nil, meal: meal, api: self) }
        return try await localFallback {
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
        } local: {
            try await OfflineStore.shared.edit(id: entry.id, grams: entry.grams, productID: nil, meal: meal, api: self)
        }
    }

    func updateEntry(id: String, grams: Double, productID: String? = nil, mealType: MealType? = nil) async throws -> Entry {
        guard grams.isFinite, grams > 0, productID?.hasPrefix("catalog:") != true else {
            throw APIError.invalidRequest
        }
        if !replaying, id.hasPrefix("offline:") || productID?.hasPrefix("offline") == true { return try await OfflineStore.shared.edit(id: id, grams: grams, productID: productID, meal: mealType, api: self) }
        return try await localFallback {
            let result: EntryEnvelope = try await sendJSON(
                "entries", method: "PATCH", body: EntryEdit(id: id, grams: grams, productId: productID, mealType: mealType)
            )
            guard result.entry.id == id,
                  productID == nil || result.entry.product.id == productID else {
                throw APIError.invalidResponse
            }
            return await diary.record(result.entry, assigned: mealType)
        } local: {
            try await OfflineStore.shared.edit(id: id, grams: grams, productID: productID, meal: mealType, api: self)
        }
    }

    func deleteEntry(id: String, date: String) async throws {
        if !replaying, id.hasPrefix("offline:") { return try await OfflineStore.shared.remove(id: id, date: date, api: self) }
        return try await localFallback {
            try await delete("entries", id: id)
            await diary.change(date, id: id, entry: nil)
        } local: {
            try await OfflineStore.shared.remove(id: id, date: date, api: self)
        }
    }

    func searchProducts(query: String, limit: Int = 50) async throws -> [Product] {
        return try await localFallback {
            let result: ProductsEnvelope = try await send("products", query: [
                .init(name: "search", value: query), .init(name: "limit", value: String(limit)),
            ])
            let products = await diary.resolveServings(result.products)
            await LocalCatalog.shared.store(products, api: self)
            return products
        } local: {
            await LocalCatalog.shared.search(query, api: self)
        }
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
        if !replaying, normalized.copyOf?.hasPrefix("offline:") == true { return try await OfflineStore.shared.create(normalized, api: self) }
        return try await localFallback {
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
            let product = await diary.recordServings(result.product, requested: normalized.servings)
            await LocalCatalog.shared.store([product], api: self)
            return product
        } local: {
            try await OfflineStore.shared.create(normalized, api: self)
        }
    }

    func resolveBarcode(_ barcode: String) async throws -> Product? {
        return try await localFallback {
            do {
                let result: ProductEnvelope = try await sendJSON(
                    "products/barcode", method: "POST", body: ["barcode": barcode]
                )
                let resolved = await diary.resolveServings([result.product])
                await LocalCatalog.shared.store(resolved, api: self)
                return resolved.first
            } catch APIError.failed(status: 404, message: _) {
                return nil
            }
        } local: {
            try await OfflineStore.shared.barcode(barcode, api: self)
        }
    }

    func productServingDetails(id: String) async throws -> Product {
        let offline = await OfflineStore.shared.isOffline(api: self)
        if id.hasPrefix("offline") || offline {
            guard let cached = await OfflineStore.shared.product(id: id, api: self) else { throw APIError.invalidRequest }
            return cached
        }
        let result: ProductEnvelope = try await sendJSON("yazio", method: "POST", body: ["id": id])
        guard result.product.id == id else { throw APIError.invalidResponse }
        return result.product
    }

    func weights(timed: Bool = false) async throws -> [Weight] {
        let result: WeightsEnvelope? = try await metricRead {
            try await send("weights", query: timed ? [.init(name: "timed", value: "1")] : [])
        }
        guard userID != nil else { return result?.weights ?? [] }
        return try await OfflineMetrics.shared.weights(api: self, timed: timed, remote: result?.weights)
    }

    private func metricRead<T: Sendable>(_ fetch: () async throws -> T) async throws -> T? {
        if await OfflineStore.shared.isOffline(api: self) { return nil }
        do { return try await fetch() }
        catch {
            guard managedConnection, userID != nil, !Task.isCancelled, ConnectionRegion.needsCheck(error) else { throw error }
            return nil
        }
    }

    func saveWeight(kg: Double, date: String, time: String? = nil) async throws -> Weight {
        guard kg.isFinite, kg > 0 else { throw APIError.invalidRequest }
        let item = Weight(id: "offline-" + UUID().uuidString, kg: kg, date: date, time: time)
        guard case .weight(let saved) = try await OfflineMetrics.shared.submit(.weight(item), api: self)
        else { throw APIError.invalidResponse }
        return saved
    }

    func deleteWeight(id: String) async throws {
        _ = try await OfflineMetrics.shared.submit(.removeWeight(id), api: self)
    }

    func goals(date: String) async throws -> GoalSnapshot {
        try await diary.goals(date) { [self] in
            let remote: GoalSnapshot? = try await metricRead {
                let result: GoalsEnvelope = try await send("goals", query: [
                    .init(name: "date", value: date),
                    .init(name: "timeZone", value: TimeZone.autoupdatingCurrent.identifier),
                ])
                return GoalSnapshot(daily: result.goals, current: result.currentGoals ?? result.goals)
            }
            if userID != nil, let saved = try await OfflineMetrics.shared.goals(api: self, date: date, remote: remote) {
                return saved
            }
            if let remote { return remote }
            if let cached = await diary.cachedGoals(date) { return cached }
            return GoalSnapshot(daily: .standard, current: .standard)
        }
    }

    func saveGoals(_ goals: Goals) async throws -> Goals {
        let date = DiaryDay.key(.now)
        guard case .goals(let saved, _) = try await OfflineMetrics.shared.submit(.goals(goals, date), api: self)
        else { throw APIError.invalidResponse }
        await diary.savedGoals(saved, today: date)
        return saved
    }

    func remoteRoutineDays(from: String, to: String) async throws -> [RoutineDay] {
        let result: RoutineDaysEnvelope = try await send("routines", query: [
            .init(name: "from", value: from), .init(name: "to", value: to),
        ])
        return result.days
    }

    func routineDays(from: String, to: String) async throws -> [RoutineDay] {
        await HomeActionsHandler.flushMarks(userID: userID)
        let remote = try await metricRead { try await remoteRoutineDays(from: from, to: to) }
        guard let userID else { return remote ?? [] }
        var days = try await OfflineMetrics.shared.days(api: self, from: from, to: to, remote: remote)
        guard let edits = await HomeActionsHandler.pending(for: userID) else { return days }
        for edit in edits {
            if let d = days.firstIndex(where: { $0.date == edit.date }),
               let i = days[d].items.firstIndex(where: { $0.id == edit.id }) {
                days[d].items[i].completed = edit.desired
            }
        }
        return days
    }

    func createRoutine(
        title: String, date: String, recurrence: RoutineRecurrence, weekdays: [Int]? = nil
    ) async throws -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw APIError.invalidRequest }
        let draft = RoutineDraft(title: title, date: date, recurrence: recurrence, weekdays: weekdays)
        let change = MetricChange.create("offline-" + UUID().uuidString, draft)
        guard case .create(let id, _) = try await OfflineMetrics.shared.submit(change, api: self)
        else { throw APIError.invalidResponse }
        return id
    }

    func setRoutineCompletion(id: String, date: String, completed: Bool, timeout: TimeInterval = 60) async throws {
        _ = try await OfflineMetrics.shared.submit(.mark(id, date, completed), api: self, timeout: timeout)
    }

    func renameRoutine(id: String, title: String) async throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw APIError.invalidRequest }
        _ = try await OfflineMetrics.shared.submit(.rename(id, title), api: self)
    }

    func archiveRoutine(id: String, date: String) async throws {
        _ = try await OfflineMetrics.shared.submit(.archive(id, date), api: self)
    }

    func sendMetric(_ change: MetricChange, timeout: TimeInterval) async throws -> MetricChange {
        switch change {
        case .weight(let item):
            let result: WeightEnvelope = try await sendJSON(
                "weights", method: item.time == nil ? "POST" : "PUT",
                body: NewWeight(kg: item.kg, date: item.date, time: item.time)
            )
            guard result.weight.date == item.date, result.weight.time == item.time else { throw APIError.invalidResponse }
            return .weight(result.weight)
        case .removeWeight(let id):
            try await delete("weights", id: id)
        case .goals(let goals, let date):
            let update = GoalUpdate(
                cal: goals.cal, prot: goals.prot, fat: goals.fat, carb: goals.carb,
                mode: goals.mode, timeZone: TimeZone.autoupdatingCurrent.identifier
            )
            let result: GoalsEnvelope = try await sendJSON("goals", method: "PUT", body: update)
            guard result.goals.hasSameTargets(as: goals) else { throw APIError.goalsNotSaved }
            return .goals(result.goals, date)
        case .create(_, let draft):
            let result: RoutineIDEnvelope = try await sendJSON("routines", method: "POST", body: draft)
            return .create(result.id, draft)
        case .mark(let id, let date, let completed):
            let completion = RoutineCompletion(id: id, date: date, completed: completed)
            _ = try await responseData(
                "routines/completion", method: "PUT", contentType: "application/json",
                body: JSONEncoder().encode(completion), timeout: timeout
            )
        case .rename(let id, let title):
            _ = try await responseData(
                "routines", method: "PATCH", contentType: "application/json",
                body: JSONEncoder().encode(RoutineRename(id: id, title: title))
            )
        case .archive(let id, let date):
            _ = try await responseData("routines", method: "DELETE", query: [
                .init(name: "id", value: id), .init(name: "date", value: date),
            ])
        }
        return change
    }

    func recipes() async throws -> [Recipe] {
        if replaying || userID == nil {
            let result: RecipesEnvelope = try await send("recipes")
            return result.recipes
        }
        let remote: RecipesEnvelope? = try await metricRead { try await send("recipes") }
        return try await OfflineRecipes.shared.list(api: self, remote: remote?.recipes)
    }

    func createRecipe(_ draft: RecipeDraft) async throws -> Recipe {
        var normalized = draft
        normalized.name = ProductLimits.name(draft.name)
        guard normalized.name.count >= 2 else { throw APIError.invalidRequest }
        if !replaying, userID != nil {
            return try await OfflineRecipes.shared.create(normalized, api: self)
        }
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

    func parseVoiceMeal(transcript: String, partial: Bool) async throws -> VoiceMeal {
        let transcript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !transcript.isEmpty else { throw APIError.invalidRequest }
        struct Draft: Encodable {
            let transcript: String
            let partial: Bool
        }
        do {
            return try await send(
                "voice-meal", method: "POST", contentType: "application/json",
                body: JSONEncoder().encode(Draft(transcript: transcript, partial: partial)),
                timeout: partial ? 12 : 30
            )
        } catch {
            guard managedConnection, !Task.isCancelled, ConnectionRegion.needsCheck(error) else { throw error }
            return VoiceMeal.local(transcript)
        }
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
        if managedConnection, !replaying, !path.hasPrefix("auth/"),
           await ConnectionPresenter.shared.isOffline { throw APIError.noReadyRoute }
        let data: Data
        do {
            data = try await transport(
                path, method: method, query: query, contentType: contentType, body: body, timeout: timeout
            )
            if managedConnection { await ConnectionPresenter.shared.restored() }
        } catch {
            if managedConnection, !Task.isCancelled, ConnectionRegion.needsCheck(error) {
                await ConnectionPresenter.shared.failed()
            }
            throw error
        }
        return data
    }

    private func transport(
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

private struct RoutineDaysEnvelope: Decodable { let days: [RoutineDay] }
private struct RoutineIDEnvelope: Decodable { let id: String }
private struct NewEntry: Encodable { let productId: String; let grams: Double; let date: String; let mealType: MealType }
private struct EntryEdit: Encodable { let id: String; let grams: Double; let productId: String?; let mealType: MealType? }
private struct NewWeight: Encodable { let kg: Double; let date: String; let time: String? }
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
