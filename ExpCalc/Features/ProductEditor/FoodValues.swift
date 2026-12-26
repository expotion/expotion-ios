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
        L("%@ · %@ г", customName ?? name.capitalized, formatServingNumber(gramsPerUnit ?? 0))
    }

    var defaultLabel: String {
        let mass = L("%@ г", formatServingNumber(grams))
        guard key != "gram" else { return mass }
        let unit: String
        if Bundle.main.preferredLocalizations.first == "en" {
            unit = quantity == 1 ? names.0 : names.1
        } else if let integer = Int(exactly: quantity) {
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
        case "slice": (L("кусочек"), L("кусочка"), L("кусочков"))
        case "piece", "each", "whole": (L("штука"), L("штуки"), L("штук"))
        case "package": (L("упаковка"), L("упаковки"), L("упаковок"))
        case "bag": (L("пакет"), L("пакета"), L("пакетов"))
        case "bottle": (L("бутылка"), L("бутылки"), L("бутылок"))
        case "can": (L("банка"), L("банки"), L("банок"))
        case "bar": (L("батончик"), L("батончика"), L("батончиков"))
        case "glass": (L("стакан"), L("стакана"), L("стаканов"))
        case "cup": (L("чашка"), L("чашки"), L("чашек"))
        case "bowl": (L("миска"), L("миски"), L("мисок"))
        case "tablespoon": (L("столовая ложка"), L("столовые ложки"), L("столовых ложек"))
        case "teaspoon": (L("чайная ложка"), L("чайные ложки"), L("чайных ложек"))
        case "cookie": (L("печенье"), L("печенья"), L("печений"))
        case "candy": (L("конфета"), L("конфеты"), L("конфет"))
        default: (L("порция"), L("порции"), L("порций"))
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
