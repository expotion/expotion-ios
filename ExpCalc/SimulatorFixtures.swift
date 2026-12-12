#if DEBUG
import Foundation

enum SimulatorFixtures {
    static let api: APIClient = {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureProtocol.self]
        let userID = ProcessInfo.processInfo.arguments.contains("-slowDiaryFixture") ? UUID().uuidString : "simulator"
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
    private let lock = NSLock()
    private let product = Product(id: "buckwheat", name: "Гречка", caloriesPer100g: 110, proteinPer100g: 4, fatPer100g: 1, carbsPer100g: 21)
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
                : [original]
            let encoder = JSONEncoder()

            switch (request.httpMethod, url.path) {
            case ("GET", "/api/entries"):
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
                return (200, try encoder.encode(["goals": daily, "currentGoals": currentGoals]))
            case ("PUT", "/api/goals"):
                currentGoals = try JSONDecoder().decode(Goals.self, from: requestBytes(request))
                goalHistory[DiaryDay.key(.now)] = currentGoals
                return (200, try encoder.encode(["goals": currentGoals]))
            case ("GET", "/api/weights"):
                let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                let timed = query.contains { $0.name == "timed" && $0.value == "1" }
                let records = weights.filter { timed || $0.time == nil }
                return (200, try encoder.encode(["weights": records]))
            case ("PUT", "/api/weights"):
                struct TimedInput: Decodable {
                    let kg: Double
                    let date: String
                    let time: String
                }
                let input = try JSONDecoder().decode(TimedInput.self, from: requestBytes(request))
                let id = "timed-\(input.date)-\(input.time)"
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
