import Foundation

extension Notification.Name {
    static let offlineSyncFinished = Notification.Name("Expotion.offlineSyncFinished")
}

actor OfflineStore {
    static let shared = OfflineStore()
    private var snapshots: AccountSnapshotStore<FoodMutationQueue>
    private var syncing = Set<URL>()

    func retire(_ api: any StorageIdentity) throws {
        try snapshots.retire(api)
    }

    init(directory: URL = .applicationSupportDirectory) {
        snapshots = AccountSnapshotStore(directory: directory, prefix: "offline-food")
    }

    func read(_ api: any StorageIdentity) throws -> FoodMutationQueue {
        guard api.userID?.isEmpty == false else { return FoodMutationQueue() }
        let file = try snapshots.file(api)
        return try snapshots.read(file, default: FoodMutationQueue())
    }

    func save(_ queue: FoodMutationQueue, _ api: any StorageIdentity) throws {
        let file = try snapshots.file(api)
        try snapshots.save(queue, to: file)
    }

    func isOffline(api: any ConnectionState) async -> Bool {
        await api.isOffline
    }
    func pendingCount(api: any StorageIdentity) async -> Int {
        guard api.userID != nil else { return 0 }
        guard let q = try? read(api) else { return 1 }
        let metrics = await OfflineMetrics.shared.pendingCount(api: api)
        let recipes = await OfflineRecipes.shared.pendingCount(api: api)
        return metrics + recipes + q.creations.count + q.changes.count
    }
    func products(api: any StorageIdentity) async -> [Product] {
        let own = (try? read(api).creations.map(\.product)) ?? []
        return await own + OfflineRecipes.shared.products(api: api)
    }
    func product(id: String, api: any DiaryStorage) async -> Product? {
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
    func create(_ draft: ProductDraft, api: any StorageIdentity) async throws -> Product {
        let p = Product(id: "offline:" + UUID().uuidString, name: draft.name, brand: draft.brand,
                        barcode: draft.barcode, caloriesPer100g: draft.caloriesPer100g,
                        proteinPer100g: draft.proteinPer100g, fatPer100g: draft.fatPer100g,
                        carbsPer100g: draft.carbsPer100g, servings: draft.servings, isMine: true)
        var q = try read(api)
        q.creations.append(.init(product: p, draft: draft))
        try save(q, api)
        await LocalCatalog.shared.store([p], api: api)
        return p
    }
    func editPendingProduct(id: String, draft: ProductDraft, api: any StorageIdentity) throws -> Product {
        var queue = try read(api)
        let file = try snapshots.file(api)
        guard !syncing.contains(file),
              let index = queue.creations.firstIndex(where: { $0.product.id == id }),
              queue.creations[index].baseline == nil, let original = queue.creations[index].draft,
              queue.creations[index].product.isMine == true else {
            throw APIError.failed(status: 409, message: L("Дождитесь синхронизации продукта и откройте его снова."))
        }
        var value = draft
        value.copyOf = original.copyOf
        if value.copyOf != nil { value.barcode = nil }
        let product = Product(id: id, name: value.name, brand: value.brand, barcode: value.barcode,
                              caloriesPer100g: value.caloriesPer100g, proteinPer100g: value.proteinPer100g,
                              fatPer100g: value.fatPer100g, carbsPer100g: value.carbsPer100g,
                              servings: value.servings, isMine: true)
        queue.creations[index] = .init(product: product, draft: value)
        queue.replaceProduct(product)
        try save(queue, api)
        return product
    }

    func refreshQueuedProduct(_ product: Product, api: any StorageIdentity) {
        guard var queue = try? read(api), queue.replaceProduct(product) else { return }
        try? save(queue, api)
    }

    func barcode(_ code: String, api: any StorageIdentity) async throws -> Product? {
        if let p = await products(api: api).first(where: { $0.barcode == code }) { return p }
        guard var p = await LocalCatalog.shared.byBarcode(code, api: api) else { return nil }
        guard p.catalog == true || p.id.hasPrefix("catalog:") else { return p }
        p = Product(id: "offline:" + UUID().uuidString, name: p.name, brand: p.brand, barcode: code,
                    caloriesPer100g: p.caloriesPer100g, proteinPer100g: p.proteinPer100g,
                    fatPer100g: p.fatPer100g, carbsPer100g: p.carbsPer100g, serving: p.serving, servings: p.servings)
        var q = try read(api)
        if let existing = q.creations.first(where: { $0.product.barcode == code }) { return existing.product }
        q.creations.append(.init(product: p, draft: nil))
        try save(q, api)
        return p
    }

    func merged(_ rows: [Entry], from: String, to: String, api: any StorageIdentity) throws -> [Entry] {
        try read(api).merged(rows, from: from, to: to)
    }

    func insert(productID: String, grams: Double, date: String, meal: MealType, api: any DiaryStorage) async throws -> Entry {
        guard let product = await product(id: productID, api: api) else { throw APIError.invalidRequest }
        let row = Entry(id: "offline:" + UUID().uuidString, grams: grams, date: date, product: product,
                        mealType: meal, createdAt: Date.now.ISO8601Format())
        var q = try read(api)
        q.changes.append(.init(kind: .insert, row: row))
        try save(q, api)
        await LocalCatalog.shared.storeEntries([row], api: api)
        return await api.diary.record(row)
    }
    func edit(id: String, grams: Double, productID: String?, meal: MealType?, api: any DiaryStorage) async throws -> Entry {
        let cached = await api.diary.knownEntry(id)
        guard let old = try read(api).changes.last(where: { $0.row.id == id })?.row ?? cached else { throw APIError.invalidRequest }
        var p = old.product
        if let productID, productID != p.id {
            guard let replacement = await product(id: productID, api: api) else { throw APIError.invalidRequest }
            p = replacement
        }
        let row = Entry(id: id, grams: grams, date: old.date, product: p, mealType: meal ?? old.mealType, createdAt: old.createdAt)
        var q = try read(api)
        q.changes.append(.init(kind: .edit, row: row))
        try save(q, api)
        return await api.diary.record(row)
    }
    func remove(id: String, date: String, api: any DiaryStorage) async throws {
        let cached = await api.diary.knownEntry(id)
        var q = try read(api)
        guard let row = q.changes.last(where: { $0.row.id == id })?.row ?? cached else { throw APIError.invalidRequest }
        q.changes.append(.init(kind: .remove, row: row))
        try save(q, api)
        await api.diary.change(date, id: id, entry: nil)
    }

    func sync(api: some SyncScope) async {
        guard let url = try? snapshots.file(api), syncing.insert(url).inserted else { return }
        defer { syncing.remove(url) }
        await OfflineSyncEngine.run(on: self, api: api)
    }
}
