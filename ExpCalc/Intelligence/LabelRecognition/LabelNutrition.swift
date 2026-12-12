import Foundation

/// One OCR frame, with each table row assembled from left to right.
nonisolated struct LabelNutrition: Equatable, Sendable {
    var calories: Double? = nil
    var protein: Double? = nil
    var fat: Double? = nil
    var carbs: Double? = nil

    var hasValues: Bool { calories != nil || protein != nil || fat != nil || carbs != nil }

    private enum Field { case energy, protein, fat, carbs, other }

    // Compile once. The recognizer can supply several observations per second.
    private static let basis = try! NSRegularExpression(
        pattern: #"(?<![\d.,])(?:на\s*|per\s*)?1[0oо]{2}\s*(?:г(?:рамм(?:ов)?)?|g(?:rams?)?)\b"#
    )
    private static let portion = try! NSRegularExpression(
        pattern: #"\b(?:(?:на|в)\s+(?:1\s*)?порци[юия]|порция|(?:per\s+|1\s+)?serving|per\s+portion)\b"#
    )
    private static let labels = try! NSRegularExpression(
        pattern: #"\b(?:(saturated fats?|trans fats?|(?:mono|poly)unsaturated fats?|of which|из них|в том числе|насыщенн\p{L}*|сахар\p{L}*|клетчатк\p{L}*|соль|пищевые волокна|sugars?|sodium|salt|fibre|fiber|cholesterol)|(энергетическая ценность|калорийность|калории|energy|calories?)|(бел(?:ки|ка|ков|ок)|proteins?)|((?:total )?fats?|жир(?:ы|а|ов)?)|((?:total )?(?:carbohydrates?|carbs?)|углевод(?:ы|ов|а)?))\b"#
    )
    private static let numbers = try! NSRegularExpression(
        pattern: #"((?:[<>≤≥]\s*|[−-])?\d+(?:[,.]\s*\d+)?)\s*(ккал|kcal|кдж|kj|мг|mg|г|g|%|мл|ml)?"#
    )

    static func parse(_ lines: [String]) -> LabelNutrition {
        var result = LabelNutrition()
        var column: Int?
        var multiple = false
        var pending: Field?
        var previousServingHeader = false
        for line in lines.flatMap({ $0.split(whereSeparator: \.isNewline) }) {
            let text = line.lowercased().trimmingCharacters(in: .whitespaces) as NSString
            let range = NSRange(location: 0, length: text.length)
            let header = basis.firstMatch(in: text as String, range: range)
            let serving = portion.firstMatch(in: text as String, range: range)
            var start = 0
            let nutrient = labels.firstMatch(in: text as String, range: range)
            let packageSize = text.contains("нетто") || text.contains("net weight") ||
                text.contains("serving size") || text.contains("размер порции")
            if let header, !packageSize, pending == nil,
               header.range.location < (nutrient?.range.location ?? NSNotFound) ||
                text.substring(with: header.range).hasPrefix("на") ||
                text.substring(with: header.range).hasPrefix("per") {
                multiple = serving != nil || previousServingHeader
                column = previousServingHeader || (serving?.range.location ?? NSNotFound) < header.range.location ? 1 : 0
                start = NSMaxRange(header.range)
                pending = nutrient?.range(at: 2).location == 0 ? .energy : nil
            } else if serving != nil {
                if column != nil && result == LabelNutrition() {
                    multiple = true
                } else {
                    column = nil
                }
                previousServingHeader = !packageSize
                pending = nil
                continue
            }
            previousServingHeader = false
            guard let column else { continue }
            let row = NSRange(location: start, length: text.length - start)
            let matches = labels.matches(in: text as String, range: row)
            if matches.isEmpty {
                // A label and its value sometimes arrive as two successive OCR lines.
                result.read(text.substring(with: row), field: pending, column: column, multiple: multiple)
                pending = nil
                continue
            }
            for (index, match) in matches.enumerated() {
                let field: Field
                if match.range(at: 2).location != NSNotFound { field = .energy }
                else if match.range(at: 3).location != NSNotFound { field = .protein }
                else if match.range(at: 4).location != NSNotFound { field = .fat }
                else if match.range(at: 5).location != NSNotFound { field = .carbs }
                else { field = .other }
                let end = index + 1 < matches.count ? matches[index + 1].range.location : text.length
                let content = text.substring(with: NSRange(location: NSMaxRange(match.range), length: end - NSMaxRange(match.range)))
                pending = content.contains(where: \.isNumber) ? nil : field
                result.read(content, field: field, column: column, multiple: multiple)
            }
        }
        return result
    }

    private mutating func read(_ row: String, field: Field?, column: Int, multiple: Bool) {
        guard field != .other else { return }
        let text = row as NSString
        let matches = Self.numbers.matches(in: row, range: NSRange(location: 0, length: text.length))
        var kcal: [Double?] = []
        var values: [Double?] = []
        for match in matches {
            let digits = text.substring(with: match.range(at: 1))
                .filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")
            let value = Double(digits)
            let unit = match.range(at: 2).location == NSNotFound ? "" : text.substring(with: match.range(at: 2))
            switch unit {
            case "ккал", "kcal": kcal.append(value)
            case "г", "g": if field != .energy { values.append(value) }
            case "": values.append(value)
            default: break
            }
        }
        func selected(_ candidates: [Double?], upTo limit: Double) -> Double? {
            guard candidates.count == (multiple ? 2 : 1), let value = candidates[column],
                  (0...limit).contains(value) else { return nil }
            return value
        }
        if calories == nil { calories = selected(kcal, upTo: Double(ProductLimits.maxCalories)) }
        switch field {
        case .energy where calories == nil && kcal.isEmpty:
            if row.contains("кдж") || row.contains("kj") {
                // Some tables put the units before a kJ/kcal pair.
                if values.count == 2, !multiple,
                   let cal = row.range(of: "ккал") ?? row.range(of: "kcal"),
                   let joules = row.range(of: "кдж") ?? row.range(of: "kj") {
                    let index = cal.lowerBound < joules.lowerBound ? 0 : 1
                    calories = selected([values[index]], upTo: Double(ProductLimits.maxCalories))
                }
            } else {
                calories = selected(values, upTo: Double(ProductLimits.maxCalories))
            }
        case .protein where protein == nil: protein = selected(values, upTo: Double(ProductLimits.maxMacro))
        case .fat where fat == nil: fat = selected(values, upTo: Double(ProductLimits.maxMacro))
        case .carbs where carbs == nil: carbs = selected(values, upTo: Double(ProductLimits.maxMacro))
        default: break
        }
    }
}
