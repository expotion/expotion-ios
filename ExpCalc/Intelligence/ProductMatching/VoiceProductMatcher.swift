import Foundation

protocol VoiceCatalogReading: Sendable {
    func candidates(for query: String) async throws -> [Product]
    func servingDetails(id: String) async throws -> Product
}

enum VoiceProductMatcher {
    static let minimumQueryLength = 2
    static let candidateLimit = 6

    // Explicit forms avoid turning similar prefixes (рис, рисовая, риски) into synonyms.
    private static let forms: [String: String] = [
        "eggs": "egg", "apples": "apple", "bananas": "banana", "oranges": "orange",
        "tomatoes": "tomato", "potatoes": "potato", "cucumbers": "cucumber", "carrots": "carrot",
        "гречку": "гречка", "гречки": "гречка", "овсянку": "овсянка", "овсянки": "овсянка",
        "кашу": "каша", "каши": "каша", "риса": "рис", "творога": "творог",
        "яйца": "яйцо", "яиц": "яйцо", "яйцами": "яйцо", "молока": "молоко",
        "кефира": "кефир", "йогурта": "йогурт", "сыра": "сыр", "хлеба": "хлеб",
        "яблока": "яблоко", "яблоки": "яблоко", "яблок": "яблоко",
        "банана": "банан", "бананов": "банан", "бананы": "банан",
        "огурца": "огурец", "огурцы": "огурец", "огурцов": "огурец",
        "помидора": "помидор", "помидоры": "помидор", "помидоров": "помидор",
        "курицу": "курица", "курицы": "курица", "грудку": "грудка", "грудки": "грудка",
        "куриную": "куриная", "куриной": "куриная", "куриные": "куриное",
        "вареные": "вареное", "вареную": "вареная", "вареной": "вареная",
        "картошку": "картошка", "картошки": "картошка", "картофеля": "картофель",
        "макарон": "макароны", "супа": "суп", "борща": "борщ", "плова": "плов",
        "салата": "салат", "сока": "сок", "чая": "чай", "воды": "вода"
    ]

    static func lookup(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "ё", with: "е")
            .replacingOccurrences(of: ",", with: ".")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "." && $0 != "%" })
            .map { forms[String($0)] ?? String($0) }
            .joined(separator: " ")
    }

    private static func exact(_ product: Product, _ phrase: String) -> Bool {
        let name = lookup(product.name)
        return name == phrase || product.brand.map { brand in
            let label = lookup(brand)
            return "\(name) \(label)" == phrase || "\(label) \(name)" == phrase
        } == true
    }

    // Promote exact catalog matches, preserving the user's recent ordering within a tier.
    static func ranked(_ products: [Product], query: String) -> [Product] {
        let phrase = lookup(query)
        var seen = Set<String>()
        var matches: [Product] = []
        var others: [Product] = []
        for candidate in products where seen.insert(candidate.id).inserted {
            if exact(candidate, phrase) { matches.append(candidate) }
            else { others.append(candidate) }
        }
        return Array((matches + others).prefix(candidateLimit))
    }

    static func bestMatch(_ products: [Product], query: String) -> Product? {
        let phrase = lookup(query)
        guard phrase.count >= minimumQueryLength, let first = products.first else { return nil }
        if exact(first, phrase) { return first }
        // Only accept an unambiguous noun with a familiar qualifier. A mention
        // inside a composite dish (e.g. рис в супе) is insufficient.
        let qualifiers: [String]
        switch phrase {
        case "яйцо": qualifiers = ["куриное"]
        case "каша": qualifiers = ["рисовая", "овсяная", "гречневая"]
        default: return nil
        }
        func qualified(_ product: Product) -> Bool {
            let name = lookup(product.name)
            return qualifiers.contains { name == "\($0) \(phrase)" || name == "\(phrase) \($0)" }
        }
        guard qualified(first), !products.dropFirst().contains(where: qualified) else { return nil }
        return first
    }
}
