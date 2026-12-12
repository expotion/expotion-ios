import Foundation
import CryptoKit

extension Notification.Name {
    static let offlineSyncFinished = Notification.Name("Expotion.offlineSyncFinished")
}

actor OfflineStore {
    static let shared = OfflineStore()
    private struct Creation: Codable {
        let product: Product
        let draft: ProductDraft?
        var baseline: Set<String>?
    }
    private struct Mutation: Codable {
        enum Kind: Codable { case insert, edit, remove }
        let kind: Kind
        let row: Entry
        var baseline: Set<String>?
    }
    private struct Queue: Codable {
        var creations = [Creation]()
        var changes = [Mutation]()
        var products = [String: Product]()
        var ids = [String: String]()
    }
    private let directory: URL
    private var queues = [URL: Queue]()
    private var syncing = Set<URL>()

    init(directory: URL = .applicationSupportDirectory) { self.directory = directory }
    private func file(_ api: APIClient) -> URL {
        let key = SHA256.hash(data: Data("\(api.cacheEnvironment):\(api.userID ?? "")".utf8))
            .map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: "offline-food-v1-\(key).json")
    }
    private func read(_ api: APIClient) throws -> Queue {
        let url = file(api)
        if let queue = queues[url] { return queue }
        guard FileManager.default.fileExists(atPath: url.path) else { return Queue() }
        let queue = try JSONDecoder().decode(Queue.self, from: Data(contentsOf: url))
        queues[url] = queue
        return queue
    }
    private func save(_ queue: Queue, _ api: APIClient) throws {
        guard api.userID?.isEmpty == false else { throw APIError.invalidRequest }
        let url = file(api)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(queue).write(to: url, options: [.atomic, .completeFileProtection])
        queues[url] = queue
    }
    func isOffline(api: APIClient) async -> Bool {
        guard api.managedConnection, !api.replaying else { return false }
        return await ConnectionPresenter.shared.isOffline
    }
    func pendingCount(api: APIClient) async -> Int {
        guard api.userID != nil else { return 0 }
        guard let q = try? read(api) else { return 1 }
        let metrics = await OfflineMetrics.shared.pendingCount(api: api)
        let recipes = await OfflineRecipes.shared.pendingCount(api: api)
        return metrics + recipes + q.creations.count + q.changes.count
    }
    func products(api: APIClient) async -> [Product] {
        let own = (try? read(api).creations.map(\.product)) ?? []
        return await own + OfflineRecipes.shared.products(api: api)
    }
    func product(id: String, api: APIClient) async -> Product? {
        if let q = try? read(api) {
            if let p = q.products[id] ?? q.creations.first(where: { $0.product.id == id })?.product { return p }
            if let p = q.changes.last(where: { $0.row.product.id == id })?.row.product { return p }
        }
        if id.hasPrefix("offline-recipe:") {
            if let mapped = await OfflineRecipes.shared.remoteID(id, api: api) {
                return await LocalCatalog.shared.product(id: mapped, api: api)
            }
            return await OfflineRecipes.shared.products(api: api).first { $0.id == id }
        }
        if let p = await LocalCatalog.shared.product(id: id, api: api) { return p }
        return await api.diary.knownProduct(id)
    }
    func create(_ draft: ProductDraft, api: APIClient) async throws -> Product {
        let p = Product(id: "offline:" + UUID().uuidString, name: draft.name, brand: draft.brand,
                        barcode: draft.barcode, caloriesPer100g: draft.caloriesPer100g,
                        proteinPer100g: draft.proteinPer100g, fatPer100g: draft.fatPer100g,
                        carbsPer100g: draft.carbsPer100g, servings: draft.servings)
        var q = try read(api)
        q.creations.append(Creation(product: p, draft: draft))
        try save(q, api)
        await LocalCatalog.shared.store([p], api: api)
        return p
    }
    func barcode(_ code: String, api: APIClient) async throws -> Product? {
        if let p = await products(api: api).first(where: { $0.barcode == code }) { return p }
        guard var p = await LocalCatalog.shared.byBarcode(code, api: api) else { return nil }
        guard p.catalog == true || p.id.hasPrefix("catalog:") else { return p }
        p = Product(id: "offline:" + UUID().uuidString, name: p.name, brand: p.brand, barcode: code,
                    caloriesPer100g: p.caloriesPer100g, proteinPer100g: p.proteinPer100g,
                    fatPer100g: p.fatPer100g, carbsPer100g: p.carbsPer100g, serving: p.serving, servings: p.servings)
        var q = try read(api)
        if let existing = q.creations.first(where: { $0.product.barcode == code }) { return existing.product }
        q.creations.append(Creation(product: p, draft: nil))
        try save(q, api)
        return p
    }

    func merged(_ rows: [Entry], from: String, to: String, api: APIClient) throws -> [Entry] {
        let q = try read(api)
        var result = rows.filter { q.ids[$0.id] == nil }
        for change in q.changes where change.row.date >= from && change.row.date <= to {
            let item = change.row
            let id = q.ids[item.id] ?? item.id
            let index = result.firstIndex { $0.id == id }
            if let index { result.remove(at: index) }
            if change.kind != .remove {
                result.insert(Entry(id: id, grams: item.grams, date: item.date,
                                    product: q.products[item.product.id] ?? item.product,
                                    mealType: item.mealType, createdAt: item.createdAt), at: index ?? 0)
            }
        }
        return result
    }
    func insert(productID: String, grams: Double, date: String, meal: MealType, api: APIClient) async throws -> Entry {
        guard let product = await product(id: productID, api: api) else { throw APIError.invalidRequest }
        let row = Entry(id: "offline:" + UUID().uuidString, grams: grams, date: date, product: product,
                        mealType: meal, createdAt: Date.now.ISO8601Format())
        var q = try read(api)
        q.changes.append(Mutation(kind: .insert, row: row))
        try save(q, api)
        await LocalCatalog.shared.storeEntries([row], api: api)
        return await api.diary.record(row)
    }
    func edit(id: String, grams: Double, productID: String?, meal: MealType?, api: APIClient) async throws -> Entry {
        let cached = await api.diary.knownEntry(id)
        guard let old = try read(api).changes.last(where: { $0.row.id == id })?.row ?? cached else { throw APIError.invalidRequest }
        var p = old.product
        if let productID, productID != p.id {
            guard let replacement = await product(id: productID, api: api) else { throw APIError.invalidRequest }
            p = replacement
        }
        let row = Entry(id: id, grams: grams, date: old.date, product: p, mealType: meal ?? old.mealType, createdAt: old.createdAt)
        var q = try read(api)
        q.changes.append(Mutation(kind: .edit, row: row))
        try save(q, api)
        return await api.diary.record(row)
    }
    func remove(id: String, date: String, api: APIClient) async throws {
        let cached = await api.diary.knownEntry(id)
        var q = try read(api)
        guard let row = q.changes.last(where: { $0.row.id == id })?.row ?? cached else { throw APIError.invalidRequest }
        q.changes.append(Mutation(kind: .remove, row: row))
        try save(q, api)
        await api.diary.change(date, id: id, entry: nil)
    }

    func sync(api: APIClient) async {
        let url = file(api)
        guard api.userID != nil, syncing.insert(url).inserted else { return }
        defer { syncing.remove(url) }
        let count = await pendingCount(api: api)
        guard count > 0 else { return }
        let remote = api.onlineOnly
        do {
            while let next = try read(api).creations.first {
                try Task.checkCancellation()
                let p = try await publish(next, api: remote)
                var q = try read(api)
                q.products[next.product.id] = p
                q.creations.removeFirst()
                try save(q, api)
                await LocalCatalog.shared.replace(id: next.product.id, with: p, api: api)
            }
        } catch { /* Leave unacknowledged writes in the durable queue. */ }
        if !Task.isCancelled { await OfflineRecipes.shared.sync(api: api) }
        do {
            while let op = try read(api).changes.first {
                try Task.checkCancellation()
                try await publish(op, api: remote)
            }
        } catch { /* Retry after connectivity returns. */ }
        if !Task.isCancelled { await OfflineMetrics.shared.sync(api: api) }
        if await pendingCount(api: api) != count {
            await MainActor.run { NotificationCenter.default.post(name: .offlineSyncFinished, object: nil) }
        }
    }

    private func publish(_ creation: Creation, api: APIClient) async throws -> Product {
        guard var draft = creation.draft else {
            guard let code = creation.product.barcode, let resolved = try await api.resolveBarcode(code) else {
                throw APIError.invalidResponse
            }
            return resolved
        }
        if let source = draft.copyOf, source.hasPrefix("offline:") {
            draft.copyOf = try read(api).products[source]?.id
        }
        // Persist the pre-write snapshot. A response can be lost after the server commits.
        let matches = try await api.searchProducts(query: draft.name).filter {
            $0.name == draft.name && $0.brand == draft.brand && $0.caloriesPer100g == draft.caloriesPer100g &&
            $0.proteinPer100g == draft.proteinPer100g && $0.fatPer100g == draft.fatPer100g &&
            $0.carbsPer100g == draft.carbsPer100g && $0.barcode == draft.barcode && $0.catalog != true
        }
        if let baseline = creation.baseline {
            if let result = matches.first(where: { !baseline.contains($0.id) }) { return result }
        } else {
            var q = try read(api)
            q.creations[0].baseline = Set(matches.map(\.id))
            try save(q, api)
        }
        return try await api.createProduct(draft)
    }

    private func publish(_ op: Mutation, api: APIClient) async throws {
        let row = op.row
        let q = try read(api)
        let id = q.ids[row.id] ?? row.id
        var productID = q.products[row.product.id]?.id ?? row.product.id
        if productID.hasPrefix("offline-recipe:") {
            guard let mapped = await OfflineRecipes.shared.remoteID(productID, api: api) else { throw APIError.invalidRequest }
            productID = mapped
        }
        guard !productID.hasPrefix("offline:") else { throw APIError.invalidRequest }
        let saved: Entry?
        switch op.kind {
        case .insert:
            let existing = try await api.entries(date: row.date)
            if let baseline = op.baseline, let match = existing.first(where: {
                !baseline.contains($0.id) && $0.product.id == productID && $0.grams == row.grams &&
                ($0.mealType == nil || $0.mealType == row.mealType)
            }) {
                saved = match
            } else {
                if op.baseline == nil {
                    var current = try read(api)
                    current.changes[0].baseline = Set(existing.map(\.id))
                    try save(current, api)
                }
                saved = try await api.forMeal(row.mealType ?? .breakfast).addEntry(productID: productID, grams: row.grams, date: row.date)
            }
        case .edit:
            saved = try await api.updateEntry(id: id, grams: row.grams, productID: productID, mealType: row.mealType)
        case .remove:
            do { try await api.deleteEntry(id: id, date: row.date) }
            catch APIError.failed(status: 404, message: _) { }
            saved = nil
        }
        var current = try read(api)
        if let saved, op.kind == .insert { current.ids[row.id] = saved.id }
        current.changes.removeFirst()
        try save(current, api)
        if row.id != saved?.id { await api.diary.change(row.date, id: row.id, entry: nil) }
        if let saved { await LocalCatalog.shared.storeEntries([saved], api: api) }
    }
}
