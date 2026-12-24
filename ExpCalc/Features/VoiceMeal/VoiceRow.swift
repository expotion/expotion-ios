import Foundation

struct VoiceRow: Identifiable {
    let id = UUID()
    var name: String
    var grams: String
    var quantity = ""
    var spokenUnit: VoiceMealUnit?
    var cookingMethod: String?
    var product: Product?
    var searchedName: String?
    var sampleID: UUID?
    // Local to the draft. A single dictation may produce several products.
    var voiceInputID: UUID?
    var entryID: String?
    var saved: Bool { entryID != nil }
    var error: String?

    mutating func apply(_ portion: SearchPortion) {
        spokenUnit = portion.unit
        quantity = portion.unit == nil ? "" : portion.text
        grams = portion.unit == nil ? portion.text : ""
    }

    var amount: Double? { positiveAmount(quantity) }

    var servingWeight: Double? {
        guard let spokenUnit, let amount else { return nil }
        return spokenUnit.grams(for: amount, in: product)
    }

    var weight: Double? {
        grams.isEmpty ? servingWeight : positiveAmount(grams)
    }

    private func positiveAmount(_ text: String) -> Double? {
        guard let value = Double(text.replacingOccurrences(of: ",", with: ".")),
              value.isFinite, value > 0, value <= VoicePolicy.maximumAmount else { return nil }
        return value
    }

    var query: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    static func formatAmount(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }

    static func merge(_ items: [VoiceMealItem], preserving rows: [VoiceRow]) -> [VoiceRow] {
        var reusableRows = rows
        return items.compactMap { item -> VoiceRow? in
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            let existingIndex = reusableRows.firstIndex { $0.query.caseInsensitiveCompare(name) == .orderedSame }
            var row = existingIndex.map { reusableRows.remove(at: $0) }
                ?? VoiceRow(name: name, grams: "", cookingMethod: item.cookingMethod)
            row.grams = item.grams.map(formatAmount) ?? ""
            row.spokenUnit = item.unit.flatMap(VoiceMealUnit.init(rawValue:))
            row.quantity = row.spokenUnit == nil ? "" : item.quantity.map(formatAmount) ?? ""
            row.cookingMethod = item.cookingMethod
            return row
        }
    }
}
