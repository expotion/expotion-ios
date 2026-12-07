import Foundation

enum LiveVoiceMealParser {
    enum Unit: Equatable, Sendable {
        case grams
        case milliliters
        case pieces
        case portions
    }

    struct Entry: Equatable, Sendable {
        let query: String
        let amount: Double?
        let unit: Unit?

        var grams: Double? { unit == .grams ? amount : nil }
    }

    private struct Measurement {
        let tokens: Range<Int>
        let amount: Double
        let unit: Unit
    }

    private static let tokenizer = try! NSRegularExpression(
        pattern: #"[-−]?\d+(?:[.,]\d+)?|[\p{L}]+(?:[-‑][\p{L}]+)*|[%.,;!?\n]"#
    )

    private static let separators: Set<String> = ["и", ",", ".", ";", "!", "?", "\n", "плюс"]
    private static let correctionWords: Set<String> = ["нет", "точнее", "вернее", "ой"]
    private static let introductions: Set<String> = [
        "а", "также", "ещё", "еще", "затем", "потом", "сегодня", "я", "съел", "съела", "ел", "ела",
        "выпил", "выпила", "добавь", "запиши", "мне", "примерно", "около", "где-то",
        "чуть", "больше", "меньше"
    ]
    private static let trailingWords: Set<String> = [
        "с", "со", "в", "на", "из", "для", "по", "без", "под", "около", "примерно", "потом"
    ]

    private static let units: [String: (Unit, Double)] = {
        var result: [String: (Unit, Double)] = [:]
        func add(_ spellings: [String], _ unit: Unit, scale: Double = 1) {
            for spelling in spellings { result[spelling] = (unit, scale) }
        }
        add(["г", "гр", "грамм", "грамма", "граммов"], .grams)
        add(["кг", "килограмм", "килограмма", "килограммов", "кило"], .grams, scale: 1_000)
        add(["мл", "миллилитр", "миллилитра", "миллилитров"], .milliliters)
        add(["л", "литр", "литра", "литров"], .milliliters, scale: 1_000)
        add(["шт", "штука", "штуки", "штук", "штуку"], .pieces)
        add(["порция", "порции", "порций", "порцию", "порциями"], .portions)
        return result
    }()

    private static let numberWords: [String: Int] = [
        "ноль": 0, "нуль": 0, "один": 1, "одна": 1, "одно": 1, "одну": 1,
        "два": 2, "две": 2, "три": 3, "четыре": 4, "пять": 5, "шесть": 6, "семь": 7,
        "восемь": 8, "девять": 9, "десять": 10, "одиннадцать": 11, "двенадцать": 12,
        "тринадцать": 13, "четырнадцать": 14, "пятнадцать": 15, "шестнадцать": 16,
        "семнадцать": 17, "восемнадцать": 18, "девятнадцать": 19, "двадцать": 20,
        "тридцать": 30, "сорок": 40, "пятьдесят": 50, "шестьдесят": 60, "семьдесят": 70,
        "восемьдесят": 80, "девяносто": 90, "сто": 100, "двести": 200, "триста": 300,
        "четыреста": 400, "пятьсот": 500, "шестьсот": 600, "семьсот": 700,
        "восемьсот": 800, "девятьсот": 900, "тысяча": 1_000, "тысячу": 1_000
    ]

    private static let halfUnits: [String: (Unit, Double)] = [
        "полкило": (.grams, 500), "полкилограмма": (.grams, 500),
        "пол-литра": (.milliliters, 500), "поллитра": (.milliliters, 500),
        "полпорции": (.portions, 0.5)
    ]

    static func parse(_ transcript: String) -> [Entry] {
        let tokens = tokenizer.matches(in: transcript, range: NSRange(transcript.startIndex..., in: transcript))
            .compactMap { Range($0.range, in: transcript).map { String(transcript[$0]) } }
        let segments = tokens.enumerated().compactMap { index, token -> String? in
            if token == ".", index > 0, ["г", "гр", "кг", "мл", "л", "шт"].contains(tokens[index - 1].lowercased()) {
                return nil
            }
            return token
        }.split { separators.contains($0.lowercased()) }
        return segments.flatMap { parseSegment(Array($0)) }
    }

    private static func parseSegment(_ words: [String]) -> [Entry] {
        let normalized = words.map { $0.lowercased().replacingOccurrences(of: "ё", with: "е") }
        let amounts = measurements(in: normalized)
        guard let firstAmount = amounts.first else {
            return makeEntry(words[...], measurement: nil).map { [$0] } ?? []
        }

        let usesPrefixAmounts = makeEntry(words[..<firstAmount.tokens.lowerBound], measurement: nil) == nil
        var entries = amounts.enumerated().compactMap { index, amount in
            let product: ArraySlice<String>
            if usesPrefixAmounts {
                let end = index + 1 < amounts.count ? amounts[index + 1].tokens.lowerBound : words.count
                product = words[amount.tokens.upperBound..<end]
            } else {
                let start = index > 0 ? amounts[index - 1].tokens.upperBound : 0
                product = words[start..<amount.tokens.lowerBound]
            }
            return makeEntry(product, measurement: amount)
        }
        if !usesPrefixAmounts, let last = amounts.last,
           let tail = makeEntry(words[last.tokens.upperBound...], measurement: nil) {
            entries.append(tail)
        }
        return entries
    }

    private static func measurements(in words: [String]) -> [Measurement] {
        // A correction between consecutive quantities keeps the food on either side.
        var measurements: [Measurement] = []
        var cursor = 0
        for index in words.indices {
            if let (unit, amount) = halfUnits[words[index]] {
                measurements.append(Measurement(tokens: index..<(index + 1),
                                                amount: amount, unit: unit))
                cursor = index + 1
            } else if let (unit, scale) = units[words[index]] {
                let preceding = words[cursor..<index]
                let start = preceding.lastIndex(where: { !isNumberToken($0) }).map { $0 + 1 } ?? cursor
                guard start < index, let amount = number(words[start..<index]) else { continue }
                let baseAmount = amount * scale
                let correction = words[cursor..<start]
                if let previous = measurements.last,
                   correction.contains(where: { correctionWords.contains($0) }),
                   correction.allSatisfy({ $0 == "а" || correctionWords.contains($0) }) {
                    measurements.removeLast()
                    measurements.append(Measurement(tokens: previous.tokens.lowerBound..<(index + 1),
                                                    amount: baseAmount, unit: unit))
                } else {
                    let signedStart = start > cursor && words[start - 1] == "минус" ? start - 1 : start
                    let signedAmount = signedStart < start ? -baseAmount : baseAmount
                    measurements.append(Measurement(tokens: signedStart..<(index + 1), amount: signedAmount, unit: unit))
                }
                cursor = index + 1
            }
        }
        return measurements
    }

    private static func isNumberToken(_ word: String) -> Bool {
        numberWords[word] != nil || ["полтора", "полторы", "половина", "целых", "целая",
                                    "десятых", "десятая", "сотых", "сотая"].contains(word) || decimal(word) != nil
    }

    private static func decimal(_ word: String) -> Double? {
        let normalized = word.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "−", with: "-")
        guard let value = Double(normalized), value.isFinite else { return nil }
        return value
    }

    private static func number(_ words: ArraySlice<String>) -> Double? {
        if words.count == 1, let word = words.first {
            if let value = decimal(word) { return value }
            if word == "полтора" || word == "полторы" { return 1.5 }
            if word == "половина" { return 0.5 }
        }
        if words.count > 1, let first = words.first, (1...3).contains(first.count),
           first.first != "0", first.allSatisfy({ $0.isASCII && $0.isNumber }),
           words.dropFirst().allSatisfy({ $0.count == 3 && $0.allSatisfy({ $0.isASCII && $0.isNumber }) }),
           let value = decimal(words.joined()) {
            return value
        }
        if let point = words.firstIndex(where: { $0 == "целых" || $0 == "целая" }),
           point + 2 < words.endIndex,
           let whole = wholeNumber(words[..<point]),
           let denom = words.last,
           let fraction = wholeNumber(words[(point + 1)..<words.index(before: words.endIndex)]) {
            if denom == "десятых" || denom == "десятая", fraction < 10 { return Double(whole) + Double(fraction) / 10 }
            if denom == "сотых" || denom == "сотая", fraction < 100 { return Double(whole) + Double(fraction) / 100 }
        }
        return wholeNumber(words).map(Double.init)
    }

    private static func wholeNumber(_ words: ArraySlice<String>) -> Int? {
        guard !words.isEmpty else { return nil }
        var total = 0
        var previousPlace = 10_000
        for word in words {
            guard let value = numberWords[word] ?? Int(word), (0...9_999).contains(value) else { return nil }
            let place: Int
            switch value {
            case 0..<10: place = 1
            case 10..<100: place = 10
            case 100..<1_000: place = 100
            default: place = 1_000
            }
            guard place < previousPlace else { return nil }
            previousPlace = value > 10 && value < 20 ? 1 : place
            total += value
        }
        return total
    }

    private static func makeEntry(_ words: ArraySlice<String>, measurement: Measurement?) -> Entry? {
        var product = words.drop(while: { introductions.contains($0.lowercased()) || correctionWords.contains($0.lowercased()) })
        if product.count >= 2, product.first?.lowercased() == "на",
           ["завтрак", "обед", "ужин", "перекус"].contains(product.dropFirst().first?.lowercased() ?? "") {
            product = product.dropFirst(2).drop(while: { introductions.contains($0.lowercased()) })
        }
        while let last = product.last?.lowercased(), trailingWords.contains(last) || isNumberToken(last) {
            product = product.dropLast()
        }
        guard !product.isEmpty,
              product.contains(where: { $0.count > 1 && !isNumberToken($0.lowercased()) && units[$0.lowercased()] == nil })
        else { return nil }
        let query = product.joined(separator: " ").replacingOccurrences(of: " %", with: "%")
        if let measurement, measurement.amount.isFinite, measurement.amount > 0 {
            return Entry(query: query, amount: measurement.amount, unit: measurement.unit)
        }
        return Entry(query: query, amount: nil, unit: nil)
    }
}
