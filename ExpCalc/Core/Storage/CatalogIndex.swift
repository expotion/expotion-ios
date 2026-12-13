import Foundation

enum CatalogCachePolicy {
    static let maximumViewedProducts = 2_000
    static let searchResultLimit = 50
    static let beginningOfHistory = "0001-01-01"
}

struct CatalogIndex: Codable {
    var products: [String: Product] = [:]
    var lastUsed: [String: String] = [:]
    var viewed: [String] = []
    // A new key invalidates legacy cursors that advanced even without ownership metadata.
    var ownershipSyncedThrough: String?

    var orderedIDs: [String] {
        lastUsed.sorted { a, b in
            a.value == b.value ? a.key < b.key : a.value > b.value
        }.map(\.key) + viewed
    }

    /// The caller applies eviction to its in-memory index only after an atomic save.
    func encoded(maximum: Int, ordered: @autoclosure () -> [String]) throws -> (CatalogIndex, Data)? {
        let encoder = JSONEncoder()
        var candidate = self
        var data = try encoder.encode(candidate)
        if maximum > 0, data.count > maximum {
            // Use the encoded size of each discarded row, including its metadata.
            // Avoid re-encoding the entire catalog after every removal.
            var remaining = data.count
            let emptySize = try encoder.encode(CatalogIndex()).count
            for id in ordered().reversed() {
                guard let product = candidate.products.removeValue(forKey: id) else { continue }
                var row = CatalogIndex(products: [id: product])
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
            guard data.count <= maximum else { return nil }
        }
        return (candidate, data)
    }
}
