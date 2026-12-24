import Foundation

/// Only a separate trailing quantity is a portion. Keep barcodes, percentages
/// and numbers embedded in names intact.
struct FoodSearchInput {
    let term: String
    let portion: SearchPortion?

    private static let suffix = try! NSRegularExpression(
        pattern: #" ([0-9]{1,6}(?:[.,][0-9]{1,6})?) *(кг|килограмм(?:а|ов)?|г|гр|грамм(?:а|ов)?|kg|g|grams?|шт|штук[аи]?|pcs?|pieces?|порц|порци[яий]|servings?|portions?)?[.,]?$"#,
        options: .caseInsensitive
    )

    init(_ raw: String) {
        let text = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let match = Self.suffix.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let number = Range(match.range(at: 1), in: text),
              let suffix = Range(match.range, in: text),
              let value = foodNumber(String(text[number])), value > 0,
              text[..<suffix.lowerBound].contains(where: \.isLetter) else {
            term = text
            portion = nil
            return
        }
        let unit = Range(match.range(at: 2), in: text).map { text[$0].lowercased() } ?? ""
        let amount = unit.hasPrefix("к") || unit == "kg" ? value * 1000 : value
        guard amount <= 100_000 else {
            term = text
            portion = nil
            return
        }
        let kind: VoiceMealUnit?
        if unit.hasPrefix("ш") || unit.hasPrefix("pc") || unit.hasPrefix("piece") {
            kind = .piece
        } else if unit.hasPrefix("порц") || unit.hasPrefix("serv") || unit.hasPrefix("port") {
            kind = .portion
        } else {
            kind = nil
        }
        term = String(text[..<suffix.lowerBound])
        portion = SearchPortion(quantity: amount, unit: kind)
    }
}

struct SearchPortion: Hashable {
    let quantity: Double
    let unit: VoiceMealUnit?

    var text: String {
        quantity.formatted(.number.grouping(.never).precision(.fractionLength(0...6)))
    }

    var hint: String {
        L("%@ %@ — укажите общий вес в граммах", text, unit?.label ?? "")
    }

    /// The preview is per result. Never replace the product’s saved default serving.
    func preview(for product: Product) -> ProductServing? {
        guard let unit else { return ProductServing(key: "gram", quantity: quantity, grams: quantity) }
        guard let grams = unit.grams(for: quantity, in: product) else { return nil }
        return ProductServing(key: unit.rawValue, quantity: quantity, grams: grams)
    }

    func draft(for product: Product) -> QuickPortionDraft {
        guard let unit else { return QuickPortionDraft(input: text) }
        guard let serving = unit.serving(in: product), unit.grams(for: quantity, in: product) != nil else {
            return QuickPortionDraft(pending: self)
        }
        return QuickPortionDraft(input: text, selected: serving)
    }
}
