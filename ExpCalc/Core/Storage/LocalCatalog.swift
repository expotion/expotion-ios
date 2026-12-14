import Foundation

/// Discardable product index. Pending mutations live in OfflineStore and are never cleared here.
actor LocalCatalog {
    static let shared = LocalCatalog()

    private let directory: URL
    private var loaded: URL?
    private var retired = Set<URL>()
    private var index = CatalogIndex()
    private var orderedIDs: [String]?
    private var searchable: [String: String] = [:]

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "ProductCache")) {
        self.directory = directory
    }

    private func file(_ api: any StorageIdentity) -> URL? {
        guard let owner = api.userID, !owner.isEmpty else { return nil }
        return AccountStorage(userID: owner, environment: api.cacheEnvironment).file("products", in: directory)
    }

    private func load(_ api: any StorageIdentity) -> Bool {
        guard let file = file(api), !retired.contains(file) else { return false }
        if loaded == file { return true }
        do {
            index = try JSONDecoder().decode(CatalogIndex.self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            index = CatalogIndex()
        } catch is DecodingError {
            index = CatalogIndex()
        } catch {
            // A locked file must not be overwritten with an empty index.
            return false
        }
        loaded = file
        orderedIDs = nil
        searchable.removeAll()
        return true
    }

    private func limitKey(_ file: URL) -> String {
        "expcalc.catalog.limit." + directory.lastPathComponent + "." + file.lastPathComponent
    }

    func limit(api: any StorageIdentity) -> Int {
        guard let file = file(api) else { return 0 }
        return UserDefaults.standard.integer(forKey: limitKey(file))
    }

    func setLimit(bytes: Int, api: any StorageIdentity) throws {
        guard bytes >= 0, load(api), let file = loaded else { throw APIError.invalidRequest }
        let previous = limit(api: api)
        if bytes > 0, size(api: api) > bytes {
            try persist(file, maximum: bytes)
        } else if previous > 0, bytes == 0 || bytes > previous {
            // Let the next history refresh refill entries evicted by the smaller budget.
            if index.ownershipSyncedThrough != nil {
                let stamp = index.ownershipSyncedThrough
                index.ownershipSyncedThrough = nil
                do { try persist(file, maximum: bytes) }
                catch { index.ownershipSyncedThrough = stamp; throw error }
            }
        }
        UserDefaults.standard.set(bytes, forKey: limitKey(file))
    }

    private func save() {
        guard let file = loaded else { return }
        orderedIDs = nil
        try? persist(file, maximum: UserDefaults.standard.integer(forKey: limitKey(file)))
    }

    private func persist(_ file: URL, maximum: Int) throws {
        guard let (candidate, data) = try index.encoded(maximum: maximum, ordered: ordered) else {
            do { try FileManager.default.removeItem(at: file) }
            catch CocoaError.fileNoSuchFile {}
            index = CatalogIndex()
            orderedIDs = nil
            searchable.removeAll()
            return
        }
        var folder = directory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var options = URLResourceValues()
        options.isExcludedFromBackup = true
        try folder.setResourceValues(options)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        if candidate.products.count != index.products.count {
            index = candidate
            orderedIDs = nil
            searchable = searchable.filter { candidate.products[$0.key] != nil }
        }
    }

    private func update(_ product: Product) {
        var value = product
        if let prior = index.products[product.id] {
            if value.isMine == nil {
                value.isMine = prior.isMine
                value.recipeId = value.recipeId ?? prior.recipeId
            }
            value.serving = value.serving ?? prior.serving
            value.servings = value.servings ?? prior.servings
        }
        index.products[product.id] = value
        searchable[product.id] = nil
    }

    private func remember(_ products: [Product]) {
        var seen = Set<String>()
        let ids = products.map(\.id).filter { seen.insert($0).inserted && index.lastUsed[$0] == nil }
        index.viewed = ids + index.viewed.filter { !seen.contains($0) }
        // The count cap applies only to search results. The optional byte limit covers both.
        for id in index.viewed.dropFirst(CatalogCachePolicy.maximumViewedProducts) where index.lastUsed[id] == nil {
            index.products[id] = nil
            searchable[id] = nil
        }
        index.viewed = Array(index.viewed.prefix(CatalogCachePolicy.maximumViewedProducts))
    }

    func store(_ products: [Product], api: any StorageIdentity) {
        guard !products.isEmpty, load(api) else { return }
        for product in products { update(product) }
        remember(products)
        save()
    }

    func storeEntries(_ entries: [Entry], api: any StorageIdentity, syncedThrough: String? = nil) {
        guard load(api) else { return }
        var changed = false
        for entry in entries {
            let id = entry.product.id
            let stamp = entry.date + "|" + (entry.createdAt ?? "")
            guard stamp >= (index.lastUsed[id] ?? "") else { continue }
            if index.lastUsed[id] == stamp, index.products[id] == entry.product { continue }
            index.lastUsed[id] = stamp
            update(entry.product)
            changed = true
        }
        if let syncedThrough {
            // Empty ranges are complete. A legacy or mixed response must be retried in full.
            let complete = entries.allSatisfy { $0.product.isMine != nil || $0.product.id.hasPrefix("offline") }
            let cursor = complete ? syncedThrough : nil
            if index.ownershipSyncedThrough != cursor {
                index.ownershipSyncedThrough = cursor
                changed = true
            }
        }
        if changed {
            index.viewed = index.viewed.filter { index.lastUsed[$0] == nil }
            save()
        }
    }

    func historyStart(api: any StorageIdentity, through day: String) -> String {
        guard load(api), let start = index.ownershipSyncedThrough else { return CatalogCachePolicy.beginningOfHistory }
        return min(start, day)
    }

    func replace(id: String, with product: Product, api: any StorageIdentity) async {
        guard load(api) else { return }
        let stamp = index.lastUsed.removeValue(forKey: id)
        index.products[id] = nil
        searchable[id] = nil
        index.viewed.removeAll { $0 == id }
        if let stamp { index.lastUsed[product.id] = max(stamp, index.lastUsed[product.id] ?? "") }
        update(product)
        remember([product])
        save()
        await ProductSearchCache.shared.clear()
    }

    private var ordered: [String] {
        if let orderedIDs { return orderedIDs }
        let keys = index.orderedIDs
        orderedIDs = keys
        return keys
    }

    func product(id: String, api: any StorageIdentity) -> Product? {
        load(api) ? index.products[id] : nil
    }

    func byBarcode(_ code: String, api: any StorageIdentity) -> Product? {
        guard load(api), !code.isEmpty else { return nil }
        var fallback: Product?
        for id in ordered {
            guard let product = index.products[id], product.barcode == code else { continue }
            if product.catalog != true && !product.id.hasPrefix("catalog:") { return product }
            if fallback == nil { fallback = product }
        }
        return fallback
    }

    func mine(_ query: String, api: any StorageIdentity) -> [Product] {
        guard load(api) else { return [] }
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        return ordered.compactMap { id in
            guard let product = index.products[id], product.isMine == true else { return nil }
            let text = [product.name, product.brand, product.barcode].compactMap { $0 }.joined(separator: " ").lowercased()
            return words.allSatisfy { text.contains($0) } ? product : nil
        }
    }

    func search(_ query: String, api: any StorageIdentity) -> [Product] {
        guard load(api) else { return [] }
        if let code = BarcodeQuery.exactCode(query) {
            return byBarcode(code, api: api).map { [$0] } ?? []
        }
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        var products: [Product] = []
        for id in ordered {
            if words.isEmpty && index.lastUsed[id] == nil { break }
            guard let product = index.products[id] else { continue }
            if !words.isEmpty {
                let name = searchable[id] ?? "\(product.name) \(product.brand ?? "")".lowercased()
                searchable[id] = name
                guard words.allSatisfy({ name.contains($0) }) else { continue }
            }
            products.append(product)
            if !words.isEmpty && products.count == CatalogCachePolicy.searchResultLimit { break }
        }
        return products
    }

    func size(api: any StorageIdentity) -> Int {
        guard let file = file(api) else { return 0 }
        return (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    func retire(_ api: any StorageIdentity) async throws {
        guard let file = file(api) else { return }
        retired.insert(file)
        UserDefaults.standard.removeObject(forKey: limitKey(file))
        try await clear(api: api)
    }

    func clear(api: any StorageIdentity) async throws {
        guard let file = file(api) else { return }
        do { try FileManager.default.removeItem(at: file) }
        catch CocoaError.fileNoSuchFile {}
        if loaded == file {
            loaded = nil
            index = CatalogIndex()
            orderedIDs = nil
            searchable.removeAll()
        }
        await ProductSearchCache.shared.clear()
    }
}
