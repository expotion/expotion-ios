import Foundation

/// Legacy servers can omit serving units on creation. Keep these overrides
/// until the server supplies them, independently of the rolling day cache.
struct ServingOverrides {
    let file: URL?
    private var localServings: [String: [ProductServing]] = [:]

    init(file: URL?) { self.file = file }
    var isEmpty: Bool { localServings.isEmpty }

    mutating func clearMemory() { localServings.removeAll() }

    mutating func restore() {
        if let file, let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([String: [ProductServing]].self, from: data) {
            localServings = saved
        }
    }

    mutating func resolve(_ products: [Product]) -> [Product] {
        guard !isEmpty else { return products }
        return products.map { resolve($0) }
    }

    mutating func record(_ product: Product, requested: [ProductServing]?) -> Product {
        if let requested {
            let returned = product.servings ?? []
            let missing = returned.isEmpty ? requested : requested.filter { $0.customName != nil && !returned.contains($0) }
            localServings[product.id] = missing.isEmpty ? nil : missing
            try? saveServings()
        }
        return resolve(product)
    }

    private func saveServings() throws {
        guard let file else { return }
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(localServings).write(to: file, options: [.atomic, .completeFileProtection])
    }

    mutating func resolve(_ product: Product) -> Product {
        guard let fallback = localServings[product.id] else { return product }
        let returned = product.servings ?? []
        let missing = returned.isEmpty ? fallback : fallback.filter { unit in
            unit.customName != nil && !returned.contains { $0.key == unit.key }
        }
        if missing != fallback {
            localServings[product.id] = missing.isEmpty ? nil : missing
            try? saveServings()
        }
        guard !missing.isEmpty else { return product }
        var result = product
        result.servings = returned + missing
        return result
    }
}
