import Foundation

extension VoiceMeal {
    // Offline input is always reviewed. Do not invent missing portions or nutritional values.
    static func local(_ text: String) -> VoiceMeal {
        let phrases = text.lowercased()
            .replacingOccurrences(of: #"(?<=\d),(?=\d)"#, with: ".", options: .regularExpression)
            .replacingOccurrences(of: #"\s+(?:и|and)\s+|[,;\n]+|\.\s+"#, with: "\n", options: .regularExpression)
        let items: [VoiceMealItem] = phrases.split(separator: "\n").compactMap { part in
            var name = String(part).trimmingCharacters(in: .whitespaces).replacingOccurrences(
                of: #"^\s*(?:(?:я\s+)?(?:съел[аи]?|выпил[аи]?|добавь)|(?:i\s+)?(?:ate|drank|had|add))\s+"#, with: "", options: .regularExpression
            )
            var grams: Double?
            var unit: VoiceMealUnit?
            var quantity: Double?
            if let range = name.range(of: #"\b\d+(?:\.\d+)?\s*(?:кг|грамм(?:ов|а)?|гр?|мл|штук(?:и|а)?|шт|порци(?:я|и|й|ю)|стакан(?:а|ов)?|чаш(?:ки|ка|ек)|kg|kilograms?|g|grams?|ml|millilit(?:er|re)s?|pieces?|pcs?|servings?|portions?|glass(?:es)?|cups?)\b"#, options: .regularExpression) {
                let value = name[range].prefix { $0.isNumber || $0 == "." }
                guard let count = Double(value), count.isFinite, count > 0 else { return nil }
                let suffix = name[range].dropFirst(value.count).trimmingCharacters(in: .whitespaces)
                switch suffix.first {
                case "к", "k": grams = count * 1000
                case "г": grams = count
                case "g" where suffix.hasPrefix("glass"): unit = .glass
                case "g": grams = count
                case "м", "m": unit = .ml
                case "ш": unit = .piece
                case "p" where suffix.hasPrefix("portion"): unit = .portion
                case "p": unit = .piece
                case "п", "s": unit = .portion
                case "с": unit = .glass
                case "ч", "c": unit = .cup
                default: break
                }
                if unit != nil { quantity = count }
                let leadingQuantity = range.lowerBound == name.startIndex
                name.removeSubrange(range)
                if leadingQuantity {
                    name = name.replacingOccurrences(of: #"^\s*of\s+"#, with: "", options: .regularExpression)
                }
            }
            name = name.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard !name.isEmpty else { return nil }
            return VoiceMealItem(name: name, grams: grams, cookingMethod: nil, quantity: quantity, unit: unit?.rawValue)
        }
        return VoiceMeal(transcript: text, items: items, local: true)
    }
}
