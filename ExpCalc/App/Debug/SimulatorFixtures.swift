#if DEBUG
import Foundation

enum SimulatorFixtures {
    static let api: APIClient = {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureProtocol.self]
        let isolated = ProcessInfo.processInfo.arguments.contains("-expcalc.proMode")
            || ProcessInfo.processInfo.arguments.contains("-featureFixture")
            || ProcessInfo.processInfo.arguments.contains("-expiredFeatureFixture")
            || ProcessInfo.processInfo.arguments.contains("-emptyHistoryFixture")
            || ProcessInfo.processInfo.arguments.contains("-slowDiaryFixture")
            || ProcessInfo.processInfo.arguments.contains("-recipeOwnershipFixture")
        let userID = ProcessInfo.processInfo.environment["EXPOTION_FIXTURE_USER"]
            ?? (isolated ? UUID().uuidString : "simulator")
        return APIClient(baseURL: URL(string: "https://fixture.invalid")!, userID: userID, session: URLSession(configuration: config))
    }()
}

private final class FixtureProtocol: URLProtocol, @unchecked Sendable {
    private static let store = FixtureStore()

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "fixture.invalid"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        if ProcessInfo.processInfo.arguments.contains("-offlineDiaryFixture") {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        do {
            let (status, data) = try Self.store.response(request, url: url)
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private final class FixtureStore: @unchecked Sendable {
    private var entriesOutageUntil: Date?
    private var guestOutageUntil: Date?
    private let lock = NSLock()
    private let product = Product(id: "buckwheat", name: "Гречка", caloriesPer100g: 110, proteinPer100g: 4, fatPer100g: 1, carbsPer100g: 21)
    private let ownershipFixture = ProcessInfo.processInfo.arguments.contains("-recipeOwnershipFixture")
    private var changedRecipe: Recipe?
    private var recipes: [Recipe] {
        var milk = Product(id: "milk", name: "Молоко 2,5%", caloriesPer100g: 52,
                           proteinPer100g: 3, fatPer100g: 2.5, carbsPer100g: 4.7)
        milk.isMine = true
        return [true, false].map { mine in
            if mine, let changedRecipe { return changedRecipe }
            let id = mine ? "mine" : "shared"
            var dish = Product(id: id, name: mine ? "Гречка с молоком" : "Молочная каша",
                               caloriesPer100g: 81, proteinPer100g: 3.5, fatPer100g: 1.75, carbsPer100g: 12.85)
            dish.brand = mine ? nil : "Milk"
            dish.isMine = mine
            dish.recipeId = "recipe-" + id
            return Recipe(id: "recipe-" + id, name: dish.name, finishedWeight: 300, product: dish,
                          ingredients: [.init(id: "first", product: product, grams: 150),
                                        .init(id: "second", product: milk, grams: 150)])
        }
    }

    private let catalog = Product(
        id: "buckwheat-dry", name: "Гречка сухая", caloriesPer100g: 343,
        serving: ProductServing(key: "portion", quantity: 1, grams: 80)
    )
    private let barcodeProduct = Product(
        id: "barcode-known", name: "Йогурт по штрихкоду", brand: "QA", barcode: "0012345678901",
        caloriesPer100g: 100, proteinPer100g: 5, fatPer100g: 4, carbsPer100g: 11
    )
    private let shortBarcodeProduct = Product(
        id: "barcode-short", name: "Короткий штрихкод", barcode: "00123456", caloriesPer100g: 80
    )
    private var accounts: [String: [String: Any]] = [:]
    private var trainingEnabled = false
    private var sessions: [String: User] = [:]
    private var consentedChallenges: Set<String> = []
    private var pendingConsents = [
        "consent@example.invalid": ["terms": "v1", "personalData": "v2"],
        "partial@example.invalid": ["personalData": "v2"]
    ]
    private var telegramReceipts: [String: Data] = [:]
    private var linkedGuests: [String: String] = [:]
    private var products: [String: Product] = [:]
    private var added: [Entry] = []
    private var edits: [String: Entry] = [:]
    private var deletedEntryIDs: Set<String> = []
    private var weights: [Weight] = {
        let today = DiaryDay.key(.now)
        guard ProcessInfo.processInfo.arguments.contains("-timedWeightSamples") else {
            return [Weight(id: "sample", kg: 72.5, date: today)]
        }
        let currentHour = Calendar.current.component(.hour, from: .now)
        return [0, 2, 4].filter { $0 != currentHour }.map { hour in
            Weight(id: "sample-\(hour)", kg: 71.8 - Double(hour) / 10, date: today,
                   time: String(format: "%02d:00", hour))
        }
    }()
    private let fixtureGoalDay = DiaryDay.key(.now)
    private let historicalGoals = Goals(cal: 1800, prot: 135, fat: 60, carb: 225)
    private var goalHistory: [String: Goals] = [:]
    private var currentGoals = Goals.standard
    private var routines = RoutineFixture.samples

    func response(_ request: URLRequest, url: URL) throws -> (Int, Data) {
        try lock.withLock {
            let today = DiaryDay.key(.now)
            let original = Entry(id: "recent", grams: 150, date: today, product: product, mealType: .breakfast)
            let invalid = Product(
                id: "legacy", name: "фрикассе из кролика в винном соусе с подливой из гуся лишний текст",
                brand: "Кабардинобалкарская птицефабрика лишний текст",
                caloriesPer100g: 1e60, proteinPer100g: 1e60, fatPer100g: 1e60, carbsPer100g: 1e60
            )
            let diary = ProcessInfo.processInfo.arguments.contains("-expcalcLegacyProduct")
                ? [Entry(id: "legacy-entry", grams: 150, date: today, product: invalid)]
                : (ProcessInfo.processInfo.arguments.contains("-emptyHistoryFixture") ? [] : [original])
            let encoder = JSONEncoder()

            let header = request.value(forHTTPHeaderField: "Authorization")
            func issue(_ user: User) throws -> (Int, Data) {
                let key = UUID().uuidString
                sessions["Bearer " + key] = user
                return (200, try encoder.encode(AuthSession(user: user, sessionToken: key)))
            }
            if !url.path.hasPrefix("/api/auth/"), let id = request.value(forHTTPHeaderField: "x-user-id"),
               (id.hasPrefix("guest-") || id == "fixture-account"), sessions[header ?? ""]?.id != id { return (401, Data()) }
            switch (request.httpMethod, url.path) {
            case ("DELETE", "/api/account"):
                guard let user = sessions[header ?? ""] else { return (401, Data()) }
                if user.email == "delete-failure@example.invalid" { return (503, Data()) }
                sessions = sessions.filter { $0.value.id != user.id }
                accounts[user.id] = nil
                return (200, Data(#"{"ok":true}"#.utf8))
            case ("GET", "/api/account"), ("PATCH", "/api/account"):
                if ProcessInfo.processInfo.arguments.contains("-missingProfileFixture") { return (404, Data()) }
                let id = request.value(forHTTPHeaderField: "x-user-id") ?? "simulator"
                let limited = ProcessInfo.processInfo.arguments.contains("-expiredFeatureFixture")
                var values: [String: Any] = accounts[id] ?? [
                    "nickname": "Expotion юнит", "telegramUsername": NSNull(),
                    "trialEndsAt": limited ? "2025-01-01T00:00:00.000Z" : "2030-01-01T00:00:00.000Z",
                    "telegramVerified": ProcessInfo.processInfo.arguments.contains("-verifiedMemberFixture"),
                    "telegramLoginEnabled": false, "fullAccess": !limited,
                    "termsAccepted": true, "personalDataAccepted": true
                ]
                if request.httpMethod == "PATCH" {
                    guard let change = try JSONSerialization.jsonObject(with: requestBytes(request)) as? [String: Any]
                        else { return (400, Data()) }
                    values.merge(change) { _, value in value }
                    accounts[id] = values
                }
                return (200, try JSONSerialization.data(withJSONObject: values))
            case ("GET", "/api/auth/session"):
                guard let user = sessions[header ?? ""] else { return (401, Data()) }
                return (200, try encoder.encode(["user": user]))
            case ("POST", "/api/auth/telegram/verify"):
                guard let header, let body = try? JSONDecoder().decode([String:String].self, from: requestBytes(request)),
                      let code = body["code"], let mode = code.first else { return (400, Data()) }
                let receipt = header + code + (body["guestToken"] ?? "")
                if let saved = telegramReceipts[receipt] { return (200, saved) }
                guard let source = sessions[header] else { return (401, Data()) }
                if mode == "E" { return (200, Data(#"{"requiresEmailVerification":true}"#.utf8)) }
                if mode == "L" { return (200, Data(#"{"linked":true}"#.utf8)) }
                guard let token = body["guestToken"], source.id == "guest-" + String(token.prefix(12)),
                      "AGR".contains(mode) else { return (409, Data()) }
                let alias = "abcdef012345" + String(token.dropFirst(12))
                let target = mode == "G" ? "guest-" + String(alias.prefix(12)) : "fixture-account"
                let user = User(id: target, email: "telegram@example.invalid")
                let key = UUID().uuidString
                sessions["Bearer " + key] = user
                var response: [String: Any] = ["user": ["id": target, "email": user.email],
                                               "sessionToken": key, "isGuest": mode == "G"]
                if mode == "G" { response["guestToken"] = alias }
                let bytes = try JSONSerialization.data(withJSONObject: response)
                telegramReceipts[receipt] = bytes
                sessions.removeValue(forKey: header)
                linkedGuests[token] = user.email
                if mode == "R" { throw URLError(.networkConnectionLost) }
                return (200, bytes)
            case ("POST", "/api/auth/logout"):
                sessions.removeValue(forKey: header ?? "")
                return (200, Data(#"{"ok":true}"#.utf8))
            case ("POST", "/api/auth"):
                return (426, Data())
            case ("POST", "/api/auth/guest"), ("POST", "/api/auth/email/consents"),
                 ("POST", "/api/auth/email/request"), ("POST", "/api/auth/email/verify"):
                guard request.value(forHTTPHeaderField: "x-user-id") == nil else { return (400, Data()) }
                guard let payload = try JSONSerialization.jsonObject(with: requestBytes(request)) as? [String: Any] else {
                    return (400, Data())
                }
                let body = payload.compactMapValues { $0 as? String }
                if body["email"] == "upgrade@example.invalid" { return (426, Data()) }
                if url.path.hasSuffix("/consents") {
                    guard payload.count == 1, let email = body["email"] else { return (400, Data()) }
                    return (200, try encoder.encode(["requiredConsents": pendingConsents[email] ?? [:]]))
                }
                if url.path.hasSuffix("/request") {
                    guard payload.count == 2, let email = body["email"],
                          let supplied = payload["consents"] as? [String: String] else { return (400, Data()) }
                    if email == "limited@example.invalid" {
                        return (429, Data(#"{"error":"retry","retryAfter":27}"#.utf8))
                    }
                    let required = pendingConsents[email] ?? [:]
                    guard supplied == required else {
                        return (409, try encoder.encode(["requiredConsents": required]))
                    }
                    consentedChallenges.insert(email)
                    return (200, Data(#"{"ok":true,"retryAfter":60,"consentFlow":2}"#.utf8))
                }
                guard payload["consents"] == nil else { return (400, Data()) }
                if let email = body["email"], pendingConsents[email] != nil, !consentedChallenges.contains(email) {
                    return (400, Data())
                }
                if body["guestToken"] == nil, url.path.hasSuffix("/verify"), body["code"] == "012345",
                   let email = body["email"], header == nil {
                    pendingConsents.removeValue(forKey: email)
                    return try issue(User(id: ["delete-success@example.invalid", "delete-failure@example.invalid"].contains(email) ? String(email.prefix { $0 != "@" }) : "fixture-account", email: email))
                }
                guard let token = body["guestToken"], token.count == 64,
                      token.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else { return (400, Data()) }
                if url.path.hasSuffix("/guest") {
                    if ProcessInfo.processInfo.arguments.contains("-recoverGuestFixture") {
                        let brief = ProcessInfo.processInfo.arguments.contains("-briefOutage")
                        let end = guestOutageUntil ?? Date.now.addingTimeInterval(brief ? 0.2 : 15)
                        guestOutageUntil = end
                        if Date.now < end { return (503, Data()) }
                    }
                    guard linkedGuests[token] == nil else { return (409, Data()) }
                    return try issue(User(id: "guest-" + String(token.prefix(12)), email: "private@example.invalid"))
                }
                guard let email = body["email"], body["code"] == "012345" else {
                    return (400, try encoder.encode(["error": "Неверный код"]))
                }
                if email == "tg-recovery@example.invalid" || body["telegramCode"] != nil {
                    guard email == "tg-recovery@example.invalid", let header,
                          let tg = body["telegramCode"], tg == String(repeating: "E", count: 43),
                          sessions[header]?.id == "guest-" + String(token.prefix(12)) else { return (409, Data()) }
                    let user = User(id: "fixture-account", email: email)
                    let key = UUID().uuidString
                    sessions["Bearer " + key] = user
                    let response: [String: Any] = ["user": ["id": user.id, "email": email],
                                                   "sessionToken": key, "isGuest": false]
                    telegramReceipts[header + tg + token] = try JSONSerialization.data(withJSONObject: response)
                    sessions.removeValue(forKey: header)
                    linkedGuests[token] = email
                    throw URLError(.networkConnectionLost)
                }
                if let owner = linkedGuests[token], owner != email { return (409, Data()) }
                let first = linkedGuests[token] == nil
                if first && sessions[header ?? ""]?.id != "guest-" + String(token.prefix(12)) { return (401, Data()) }
                pendingConsents.removeValue(forKey: email)
                sessions.removeValue(forKey: header ?? "")
                linkedGuests[token] = email
                if first && email == "lost@example.invalid" { throw URLError(.networkConnectionLost) }
                return try issue(User(id: ["delete-success@example.invalid", "delete-failure@example.invalid"].contains(email) ? String(email.prefix { $0 != "@" }) : "fixture-account", email: email))
            case ("GET", "/api/entries"):
                if ProcessInfo.processInfo.arguments.contains("-recoverEntriesFixture") {
                    let end = entriesOutageUntil ?? Date.now.addingTimeInterval(12)
                    entriesOutageUntil = end
                    if Date.now < end { return (503, Data()) }
                }
                let date = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "date" }?.value
                let entries = (added.reversed() + diary).map { edits[$0.id] ?? $0 }
                struct DiaryResponse: Encodable {
                    let entries: [Entry]
                    let supportsMealTypes = true
                }
                return (200, try encoder.encode(DiaryResponse(entries: entries.filter {
                    !deletedEntryIDs.contains($0.id) && (date == nil || $0.date == date)
                })))
            case ("DELETE", "/api/entries"):
                guard let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value
                else { return (400, try encoder.encode(["error": "Нет ID записи."])) }
                deletedEntryIDs.insert(id)
                return (200, try encoder.encode(["success": true]))
            case ("POST", "/api/entries"):
                let amount = try JSONDecoder().decode(EntryInput.self, from: requestBytes(request))
                let entry = Entry(id: "new-\(added.count)", grams: amount.grams, date: amount.date ?? today, product: products[amount.productId] ?? product, mealType: amount.mealType)
                added.append(entry)
                return (201, try encoder.encode(["entry": entry]))
            case ("PATCH", "/api/entries"):
                let patch = try JSONDecoder().decode(EntryPatch.self, from: requestBytes(request))
                guard let previous = (added + [original]).first(where: { $0.id == patch.id }),
                      let selected = ([product, catalog] + Array(products.values)).first(where: { $0.id == (patch.productId ?? (edits[patch.id] ?? previous).product.id) })
                else { return (404, try encoder.encode(["error": "Запись или продукт не найдены."])) }
                let current = edits[patch.id] ?? previous
                let updated = Entry(id: current.id, grams: patch.grams ?? current.grams, date: current.date,
                                    product: selected, mealType: patch.mealType ?? current.mealType)
                edits[patch.id] = updated
                return (200, try encoder.encode(["entry": updated]))
            case ("POST", "/api/ai-product"):
                return (200, Data("""
                    {"name":"TestMenuProduct","brand":"QA","caloriesPer100g":120,
                     "proteinPer100g":5,"fatPer100g":4,"carbsPer100g":16,"confidence":"high"}
                    """.utf8))
            case ("POST", "/api/products"):
                let draft = try JSONDecoder().decode(ProductDraft.self, from: requestBytes(request))
                let created = Product(
                    id: "created-\(products.count)", name: draft.name, brand: draft.brand, barcode: draft.barcode,
                    caloriesPer100g: draft.caloriesPer100g, proteinPer100g: draft.proteinPer100g,
                    fatPer100g: draft.fatPer100g, carbsPer100g: draft.carbsPer100g, servings: draft.servings
                )
                products[created.id] = created
                return (201, try encoder.encode(["product": created]))
            case ("PATCH", "/api/products") where ownershipFixture:
                struct Edit: Decodable { let id: String }
                let data = requestBytes(request)
                let edit = try JSONDecoder().decode(Edit.self, from: data)
                let draft = try JSONDecoder().decode(ProductDraft.self, from: data)
                guard edit.id == "milk" else { return (403, Data()) }
                let result = Product(id: edit.id, name: draft.name, brand: draft.brand, barcode: draft.barcode,
                                     caloriesPer100g: draft.caloriesPer100g, proteinPer100g: draft.proteinPer100g,
                                     fatPer100g: draft.fatPer100g, carbsPer100g: draft.carbsPer100g,
                                     servings: draft.servings, isMine: true)
                products[result.id] = result
                return (200, try encoder.encode(["product": result]))
            case ("GET", "/api/products") where ownershipFixture:
                let params = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                let mine = params.contains { $0.name == "mine" && $0.value == "1" }
                let query = params.first { $0.name == (mine ? "q" : "search") }?.value ?? ""
                let dishes = recipes
                let options = dishes.map(\.product) + [product, products["milk"] ?? dishes[0].ingredients[1].product]
                let results = options.filter {
                    let text = "\($0.name) \($0.brand ?? "")"
                    return (!mine || $0.isMine == true) && (query.isEmpty || text.localizedCaseInsensitiveContains(query))
                }
                return (200, try encoder.encode(["products": results]))
            case ("PATCH", "/api/recipes") where ownershipFixture:
                struct Edit: Decodable { let id: String; let name: String; let finishedWeight: Double }
                let edit = try JSONDecoder().decode(Edit.self, from: requestBytes(request))
                guard let current = recipes.first(where: { $0.id == edit.id && $0.product.isMine == true }) else {
                    return (403, Data())
                }
                var dish = current.product
                dish.name = edit.name
                let result = Recipe(id: current.id, name: edit.name, finishedWeight: edit.finishedWeight,
                                    product: dish, ingredients: current.ingredients)
                changedRecipe = result
                return (200, try encoder.encode(["recipe": result]))
            case ("GET", "/api/recipes") where ownershipFixture:
                let params = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                guard let id = params?.first(where: { $0.name == "productId" })?.value else {
                    return (200, try encoder.encode(["recipes": recipes.filter { $0.product.isMine == true }]))
                }
                struct Detail: Encodable { let recipe: Recipe?; let isMine: Bool }
                let dish = recipes.first { $0.product.id == id }
                return (200, try encoder.encode(Detail(recipe: dish, isMine: dish?.product.isMine == true)))
            case ("POST", "/api/voice-training/samples"):
                return (200, Data(#"{"accepted":true}"#.utf8))
            case ("GET", "/api/voice-training"), ("PUT", "/api/voice-training"), ("DELETE", "/api/voice-training"):
                if request.httpMethod == "PUT" { trainingEnabled = true }
                if request.httpMethod == "DELETE" { trainingEnabled = false }
                return (200, try JSONSerialization.data(withJSONObject: [
                    "revision": trainingEnabled ? 1 : 0,
                    "consentId": trainingEnabled ? "c08607e0-38d9-4f80-b90b-c796181927df" as Any : NSNull(),
                    "enabled": trainingEnabled, "available": true, "version": "voice-training-v1"
                ]))
            case ("POST", "/api/voice-meal") where ProcessInfo.processInfo.arguments.contains("-voiceReviewFixture"):
                return (200, Data(#"{"transcript":"гречка и чебупели","items":[{"name":"Гречка","grams":150},{"name":"Чебупели","grams":40}]}"#.utf8))
            case ("GET", "/api/products"):
                return (200, try encoder.encode(["products": [product, catalog]]))
            case ("POST", "/api/products/barcode"):
                let code = try JSONDecoder().decode(BarcodeInput.self, from: requestBytes(request)).barcode
                guard let match = barcodeMatches(code).first else {
                    return (404, try encoder.encode(["error": "Штрихкод не найден."]))
                }
                return (200, try encoder.encode(["product": match]))
            case ("GET", "/api/goals"):
                let date = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "date" }?.value
                let daily = date.map { date in
                    goalHistory.keys.filter { $0 <= date }.max().flatMap { goalHistory[$0] }
                        ?? (date < fixtureGoalDay ? historicalGoals : Goals.standard)
                } ?? currentGoals
                struct GoalResponse: Encodable {
                    let goals: Goals
                    let currentGoals: Goals
                    let hasCustomGoals: Bool
                }
                let setup = ProcessInfo.processInfo.arguments.contains("-expcalcGoalSetupTest")
                return (200, try encoder.encode(GoalResponse(
                    goals: daily, currentGoals: currentGoals, hasCustomGoals: !setup || !goalHistory.isEmpty
                )))
            case ("PUT", "/api/goals"):
                currentGoals = try JSONDecoder().decode(Goals.self, from: requestBytes(request))
                goalHistory[DiaryDay.key(.now)] = currentGoals
                return (200, try encoder.encode(["goals": currentGoals]))
            case ("GET", "/api/routines"):
                let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                guard let from = query.first(where: { $0.name == "from" })?.value.flatMap(DiaryDay.date),
                      let to = query.first(where: { $0.name == "to" })?.value.flatMap(DiaryDay.date),
                      let count = RoutineFixture.calendar.dateComponents([.day], from: from, to: to).day,
                      (0..<93).contains(count) else {
                    return (400, try encoder.encode(["error": "Некорректный диапазон дат."]))
                }
                let days = (0...count).compactMap { offset -> RoutineDay? in
                    guard let date = RoutineFixture.calendar.date(byAdding: .day, value: offset, to: from) else {
                        return nil
                    }
                    let key = DiaryDay.key(date)
                    return RoutineDay(date: key, items: routines.compactMap { $0.item(on: key) })
                }
                return (200, try encoder.encode(["days": days]))
            case ("POST", "/api/routines"):
                let draft = try JSONDecoder().decode(RoutineDraft.self, from: requestBytes(request))
                let id = UUID().uuidString
                routines.append(RoutineFixture(id: id, draft: draft))
                return (201, try encoder.encode(["id": id]))
            case ("PUT", "/api/routines/completion"):
                let update = try JSONDecoder().decode(RoutineCompletion.self, from: requestBytes(request))
                guard let index = routines.firstIndex(where: { $0.id == update.id }),
                      routines[index].item(on: update.date) != nil else {
                    return (404, try encoder.encode(["error": "Цель на эту дату не найдена."]))
                }
                if update.completed {
                    routines[index].completedDays.insert(update.date)
                } else {
                    routines[index].completedDays.remove(update.date)
                }
                return (204, Data())
            case ("PATCH", "/api/routines"):
                let update = try JSONDecoder().decode(RoutineRename.self, from: requestBytes(request))
                guard let index = routines.firstIndex(where: { $0.id == update.id }) else {
                    return (404, try encoder.encode(["error": "Цель не найдена."]))
                }
                routines[index].title = update.title
                return (200, try encoder.encode(["id": update.id]))
            case ("DELETE", "/api/routines"):
                let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                guard let id = query.first(where: { $0.name == "id" })?.value,
                      let date = query.first(where: { $0.name == "date" })?.value,
                      let index = routines.firstIndex(where: { $0.id == id }) else {
                    return (404, try encoder.encode(["error": "Цель не найдена."]))
                }
                routines[index].archivedFrom = min(routines[index].archivedFrom ?? date, date)
                return (204, Data())
            case ("GET", "/api/weights"):
                let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                let timed = query.contains { $0.name == "timed" && $0.value == "1" }
                let records = weights.filter { timed || $0.time == nil }
                return (200, try encoder.encode(["weights": records]))
            case ("POST", "/api/weights"), ("PUT", "/api/weights"):
                struct WeightInput: Decodable {
                    let kg: Double
                    let date: String
                    let time: String?
                }
                let input = try JSONDecoder().decode(WeightInput.self, from: requestBytes(request))
                let existing = weights.first { $0.date == input.date && $0.time == input.time }
                let id = existing?.id ?? (input.time.map { "timed-\(input.date)-\($0)" } ?? "daily-\(input.date)")
                let weight = Weight(id: id, kg: input.kg, date: input.date, time: input.time)
                weights.removeAll { $0.id == id }
                weights.append(weight)
                return (200, try encoder.encode(["weight": weight]))
            case ("DELETE", "/api/weights"):
                let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "id" }?.value
                guard let index = weights.firstIndex(where: { $0.id == id }) else {
                    return (404, try encoder.encode(["error": "Запись веса не найдена."]))
                }
                weights.remove(at: index)
                return (200, try encoder.encode(["success": true]))
            default:
                return (404, try encoder.encode(["error": "Для этого сценария нет тестовых данных."]))
            }
        }
    }

    private func barcodeMatches(_ code: String) -> [Product] {
        [barcodeProduct, shortBarcodeProduct].filter { $0.barcode == code }
    }

    private struct BarcodeInput: Decodable {
        let barcode: String
    }

    private struct EntryInput: Decodable {
        let productId: String
        let grams: Double
        let date: String?
        let mealType: MealType?
    }

    private struct EntryPatch: Decodable {
        let id: String
        let grams: Double?
        let mealType: MealType?
        let productId: String?
    }

    private struct RoutineFixture {
        static var calendar: Calendar {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .autoupdatingCurrent
            return calendar
        }

        static var samples: [Self] {
            guard ProcessInfo.processInfo.arguments.contains("-expcalcRoutineSamples") else { return [] }
            let pastDays = (0..<7).compactMap { calendar.date(byAdding: .day, value: -$0, to: .now) }
                .map(DiaryDay.key)
            guard let start = pastDays.last else { return [] }

            return [
                sample("focus", "Фокусная работа", start: start, completed: Set(pastDays.prefix(5))),
                sample("workout", "Тренировка", start: start, completed: Set(pastDays.dropFirst(2).prefix(3))),
                sample("review", "Подвести итоги дня", start: start, completed: Set(pastDays.dropFirst().prefix(4))),
            ]
        }

        let id: String
        var title: String
        let date: String
        let recurrence: RoutineRecurrence
        let weekdays: [Int]?
        var completedDays: Set<String> = []
        var archivedFrom: String?

        init(id: String, draft: RoutineDraft) {
            self.id = id
            title = draft.title
            date = draft.date
            recurrence = draft.recurrence
            weekdays = draft.weekdays
        }

        func item(on day: String) -> RoutineItem? {
            guard day >= date, archivedFrom.map({ day < $0 }) ?? true,
                  recurrence == .daily || day == date else { return nil }
            if recurrence == .daily, let weekdays, let dayDate = DiaryDay.date(day) {
                let weekday = (Self.calendar.component(.weekday, from: dayDate) + 5) % 7 + 1
                guard weekdays.contains(weekday) else { return nil }
            }
            return RoutineItem(id: id, title: title, completed: completedDays.contains(day))
        }

        private static func sample(_ id: String, _ title: String, start: String, completed: Set<String>) -> Self {
            var fixture = Self(id: id, draft: RoutineDraft(title: title, date: start, recurrence: .daily, weekdays: nil))
            fixture.completedDays = completed
            return fixture
        }
    }

    private func requestBytes(_ request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        var count = stream.read(&buffer, maxLength: buffer.count)
        while count > 0 {
            data.append(contentsOf: buffer.prefix(count))
            count = stream.read(&buffer, maxLength: buffer.count)
        }
        return data
    }
}
#endif
