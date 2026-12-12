import Foundation

extension VoiceMeal {
    // Offline input is always reviewed. Do not invent missing portions or nutritional values.
    static func local(_ text: String) -> VoiceMeal {
        let phrases = text.lowercased()
            .replacingOccurrences(of: #"(?<=\d),(?=\d)"#, with: ".", options: .regularExpression)
            .replacingOccurrences(of: #"\s+и\s+|[,;\n]+|\.\s+"#, with: "\n", options: .regularExpression)
        let items: [VoiceMealItem] = phrases.split(separator: "\n").compactMap { part in
            var name = String(part).replacingOccurrences(
                of: #"^\s*(я\s+)?(съел[аи]?|выпил[аи]?|добавь)\s+"#, with: "", options: .regularExpression
            )
            var grams: Double?
            var unit: VoiceMealUnit?
            var quantity: Double?
            if let range = name.range(of: #"\b\d+(?:\.\d+)?\s*(?:кг|грамм(?:ов|а)?|гр?|мл|штук(?:и|а)?|шт|порци(?:я|и|й|ю)|стакан(?:а|ов)?|чаш(?:ки|ка|ек))\b"#, options: .regularExpression) {
                let value = name[range].prefix { $0.isNumber || $0 == "." }
                guard let count = Double(value), count.isFinite, count > 0 else { return nil }
                let suffix = name[range].dropFirst(value.count).trimmingCharacters(in: .whitespaces)
                switch suffix.first {
                case "к": grams = count * 1000
                case "г": grams = count
                case "м": unit = .ml
                case "ш": unit = .piece
                case "п": unit = .portion
                case "с": unit = .glass
                case "ч": unit = .cup
                default: break
                }
                if unit != nil { quantity = count }
                name.removeSubrange(range)
            }
            name = name.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard !name.isEmpty else { return nil }
            return VoiceMealItem(name: name, grams: grams, cookingMethod: nil, quantity: quantity, unit: unit?.rawValue)
        }
        return VoiceMeal(transcript: text, items: items)
    }
}
