import Foundation
import CryptoKit

/// Discardable product index. Pending mutations live in OfflineStore and are never cleared here.
actor LocalCatalog {
    static let shared = LocalCatalog()

    private struct Index: Codable {
        var products: [String: Product] = [:]
        var lastUsed: [String: String] = [:]
        var viewed: [String] = []
        var syncedThrough: String?
    }

    private let directory: URL
    private var loaded: URL?
    private var index = Index()
    private var orderedIDs: [String]?
    private var searchable: [String: String] = [:]

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "ProductCache")) {
        self.directory = directory
    }

    private func file(_ api: APIClient) -> URL? {
        guard let owner = api.userID, !owner.isEmpty else { return nil }
        let key = SHA256.hash(data: Data("\(api.cacheEnvironment):\(owner)".utf8))
            .map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: "products-v1-\(key).json")
    }

    private func load(_ api: APIClient) -> Bool {
        guard let file = file(api) else { return false }
        if loaded == file { return true }
        do {
            index = try JSONDecoder().decode(Index.self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            index = Index()
        } catch is DecodingError {
            index = Index()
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

    func limit(api: APIClient) -> Int {
        guard let file = file(api) else { return 0 }
        return UserDefaults.standard.integer(forKey: limitKey(file))
    }

    func setLimit(bytes: Int, api: APIClient) throws {
        guard bytes >= 0, load(api), let file = loaded else { throw APIError.invalidRequest }
        let previous = limit(api: api)
        if bytes > 0, size(api: api) > bytes {
            try persist(file, maximum: bytes)
        } else if previous > 0, bytes == 0 || bytes > previous {
            // Let the next history refresh refill entries evicted by the smaller budget.
            if index.syncedThrough != nil {
                let stamp = index.syncedThrough
                index.syncedThrough = nil
                do { try persist(file, maximum: bytes) }
                catch { index.syncedThrough = stamp; throw error }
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
        let encoder = JSONEncoder()
        var candidate = index
        var data = try encoder.encode(candidate)
        if maximum > 0, data.count > maximum {
            // Use the encoded size of each discarded row, including its metadata.
            // Avoid re-encoding the entire catalog after every removal.
            var remaining = data.count
            let emptySize = try encoder.encode(Index()).count
            for id in ordered.reversed() {
                guard let product = candidate.products.removeValue(forKey: id) else { continue }
                var row = Index(products: [id: product])
                if let stamp = candidate.lastUsed.removeValue(forKey: id) {
                    row.lastUsed[id] = stamp
                    if !candidate.lastUsed.isEmpty { remaining -= 1 }
                } else {
                    row.viewed = [id]
                    if !candidate.viewed.isEmpty { candidate.viewed.removeLast() }
                    if !candidate.viewed.isEmpty { remaining -= 1 }
                }
                if !candidate.products.isEmpty { remaining -= 1 }
                remaining -= try encoder.encode(row).count - emptySize
                if remaining <= maximum { break }
            }
            data = try encoder.encode(candidate)
            if data.count > maximum {
                do { try FileManager.default.removeItem(at: file) }
                catch CocoaError.fileNoSuchFile {}
                index = Index()
                orderedIDs = nil
                searchable.removeAll()
                return
            }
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
        for id in index.viewed.dropFirst(2_000) where index.lastUsed[id] == nil {
            index.products[id] = nil
            searchable[id] = nil
        }
        index.viewed = Array(index.viewed.prefix(2_000))
    }

    func store(_ products: [Product], api: APIClient) {
        guard !products.isEmpty, load(api) else { return }
        for product in products { update(product) }
        remember(products)
        save()
    }

    func storeEntries(_ entries: [Entry], api: APIClient, syncedThrough: String? = nil) {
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
        if let syncedThrough, index.syncedThrough != syncedThrough {
            index.syncedThrough = syncedThrough
            changed = true
        }
        if changed {
            index.viewed = index.viewed.filter { index.lastUsed[$0] == nil }
            save()
        }
    }

    func historyStart(api: APIClient, through day: String) -> String {
        guard load(api), let start = index.syncedThrough else { return "0001-01-01" }
        return min(start, day)
    }

    func replace(id: String, with product: Product, api: APIClient) async {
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
        let keys = index.lastUsed.sorted { a, b in
            a.value == b.value ? a.key < b.key : a.value > b.value
        }.map(\.key) + index.viewed
        orderedIDs = keys
        return keys
    }

    func product(id: String, api: APIClient) -> Product? {
        load(api) ? index.products[id] : nil
    }

    func byBarcode(_ code: String, api: APIClient) -> Product? {
        guard load(api), !code.isEmpty else { return nil }
        var fallback: Product?
        for id in ordered {
            guard let product = index.products[id], product.barcode == code else { continue }
            if product.catalog != true && !product.id.hasPrefix("catalog:") { return product }
            if fallback == nil { fallback = product }
        }
        return fallback
    }

    func search(_ query: String, api: APIClient) -> [Product] {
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
            if !words.isEmpty && products.count == 50 { break }
        }
        return products
    }

    func size(api: APIClient) -> Int {
        guard let file = file(api) else { return 0 }
        return (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    func clear(api: APIClient) async throws {
        guard let file = file(api) else { return }
        do { try FileManager.default.removeItem(at: file) }
        catch CocoaError.fileNoSuchFile {}
        if loaded == file {
            loaded = nil
            index = Index()
            orderedIDs = nil
            searchable.removeAll()
        }
        await ProductSearchCache.shared.clear()
    }
}
