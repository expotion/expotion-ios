import Foundation

struct VoiceMeal: Decodable, Sendable {
    let transcript: String
    let items: [VoiceMealItem]
    var sampleId: String? = nil
}

struct VoiceMealItem: Decodable, Sendable {
    let name: String
    let grams: Double?
    let cookingMethod: String?
    let quantity: Double?
    let unit: String?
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
        let keys: Set<String> = switch self {
        case .ml: ["ml", "milliliter", "millilitre"]
        case .piece: ["piece", "each", "whole"]
        case .portion: ["portion", "serving"]
        case .glass: ["glass"]
        case .cup: ["cup"]
        }
        let servings = [product.serving].compactMap { $0 } + (product.servings ?? [])
        let ratios = servings.filter { keys.contains($0.key) }.compactMap(\.gramsPerUnit)
        guard let ratio = ratios.first, ratios.allSatisfy({ $0 == ratio }) else { return nil }
        let grams = ratio * quantity
        return grams.isFinite && grams > 0 && grams <= 100_000 ? grams : nil
    }
}
