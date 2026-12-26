import Foundation

struct VoiceMeal: Decodable, Sendable {
    let transcript: String
    let items: [VoiceMealItem]
    var local: Bool? = nil
    var sampleId: String? = nil
}

struct VoiceMealItem: Codable, Sendable {
    let name: String
    let grams: Double?
    let cookingMethod: String?
    let quantity: Double?
    let unit: String?

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(name, forKey: .name)
        try values.encode(grams, forKey: .grams)
        try values.encode(cookingMethod, forKey: .cookingMethod)
        try values.encode(quantity, forKey: .quantity)
        try values.encode(unit, forKey: .unit)
    }
}

enum VoiceMealUnit: String {
    case ml, piece, portion, glass, cup

    var label: String {
        switch self {
        case .ml: L("мл")
        case .piece: L("шт.")
        case .portion: L("порц.")
        case .glass: L("стак.")
        case .cup: L("чаш.")
        }
    }

    func grams(for quantity: Double, in product: Product?) -> Double? {
        guard let product, quantity.isFinite, quantity > 0 else { return nil }
        guard let ratio = serving(in: product)?.gramsPerUnit else { return nil }
        let grams = ratio * quantity
        return grams.isFinite && grams > 0 && grams <= 100_000 ? grams : nil
    }

    func serving(in product: Product) -> ProductServing? {
        let keys: Set<String> = switch self {
        case .ml: ["ml", "milliliter", "millilitre"]
        case .piece: ["piece", "each", "whole"]
        case .portion: ["portion", "serving"]
        case .glass: ["glass"]
        case .cup: ["cup"]
        }
        let servings = [product.serving].compactMap { $0 } + (product.servings ?? [])
        let matches = servings.filter { keys.contains($0.key) && $0.gramsPerUnit != nil }
        guard let first = matches.first, matches.allSatisfy({ $0.gramsPerUnit == first.gramsPerUnit }) else { return nil }
        return first
    }
}
