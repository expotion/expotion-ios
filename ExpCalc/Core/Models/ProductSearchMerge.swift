import Foundation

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
