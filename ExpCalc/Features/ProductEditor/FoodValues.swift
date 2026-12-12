import Foundation

extension Product {
    var defaultServing: ProductServing? {
        if let serving, serving.gramsPerUnit != nil { return serving }
        return servings?.first { $0.gramsPerUnit != nil }
    }
}

extension ProductServing {
    var name: String { names.0 }

    var unitLabel: String {
        "\(customName ?? name.capitalized) · \(formatServingNumber(gramsPerUnit ?? 0)) г"
    }

    var defaultLabel: String {
        let mass = "\(formatServingNumber(grams)) г"
        guard key != "gram" else { return mass }
        let unit: String
        if let integer = Int(exactly: quantity) {
            let last = integer % 10
            let decade = integer % 100
            unit = (11...14).contains(decade) ? names.2 : last == 1 ? names.0 : (2...4).contains(last) ? names.1 : names.2
        } else {
            unit = names.1
        }
        return "\(formatServingNumber(quantity)) \(unit) (\(mass))"
    }

    private var names: (String, String, String) {
        if let customName { return (customName, customName, customName) }
        return switch key {
        case "slice": ("кусочек", "кусочка", "кусочков")
        case "piece", "each", "whole": ("штука", "штуки", "штук")
        case "package": ("упаковка", "упаковки", "упаковок")
        case "bag": ("пакет", "пакета", "пакетов")
        case "bottle": ("бутылка", "бутылки", "бутылок")
        case "can": ("банка", "банки", "банок")
        case "bar": ("батончик", "батончика", "батончиков")
        case "glass": ("стакан", "стакана", "стаканов")
        case "cup": ("чашка", "чашки", "чашек")
        case "bowl": ("миска", "миски", "мисок")
        case "tablespoon": ("столовая ложка", "столовые ложки", "столовых ложек")
        case "teaspoon": ("чайная ложка", "чайные ложки", "чайных ложек")
        case "cookie": ("печенье", "печенья", "печений")
        case "candy": ("конфета", "конфеты", "конфет")
        default: ("порция", "порции", "порций")
        }
    }
}

func nonemptyFoodText(_ text: String) -> String? {
    let result = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return result.isEmpty ? nil : result
}

func foodNumber(_ text: String) -> Double? {
    let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: ",", with: ".")
    guard let value = Double(normalized), value.isFinite, value >= 0 else { return nil }
    return value
}

func formatServingNumber(_ number: Double) -> String {
    diaryNumber(number, digits: 0...3)
}

func finiteValue(_ value: Double?) -> Double? {
    guard let value, value.isFinite else { return nil }
    return value
}
