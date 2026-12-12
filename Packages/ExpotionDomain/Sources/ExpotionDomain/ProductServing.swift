import Foundation

public struct ProductServing: Codable, Hashable, Sendable {
    public static let customPrefix = "custom:"
    public var customName: String? {
        guard key.hasPrefix(Self.customPrefix) else { return nil }
        return String(key.dropFirst(Self.customPrefix.count))
    }

    public let key: String
    public let quantity: Double
    public let grams: Double

    public var gramsPerUnit: Double? {
        guard quantity.isFinite, quantity > 0, grams.isFinite, grams > 0 else { return nil }
        let value = grams / quantity
        return value.isFinite && value > 0 ? value : nil
    }

    public init(
        key: String,
        quantity: Double,
        grams: Double
    ) {
        self.key = key
        self.quantity = quantity
        self.grams = grams
    }
}
