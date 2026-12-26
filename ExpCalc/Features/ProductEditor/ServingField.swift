import Foundation

struct ServingField: Identifiable {
    static let keys = [
        "portion", "piece", "slice", "package", "bag", "bottle", "can", "bar",
        "glass", "cup", "bowl", "tablespoon", "teaspoon", "cookie", "candy"
    ]
    let id: String
    var grams = ""
    var customName: String? = nil

    var title: String {
        if let customName { return nonemptyFoodText(customName) ?? L("Название порции") }
        let name = ProductServing(key: id, quantity: 1, grams: 1).name
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    var weight: Double? {
        guard grams.count <= ProductInputLimits.numericLength, let mass = foodNumber(grams), mass > 0, mass <= ProductInputLimits.maximumServingGrams else { return nil }
        return mass
    }

    var value: ProductServing? {
        guard let mass = weight else { return nil }
        if let customName {
            guard let name = nonemptyFoodText(customName) else { return nil }
            return ProductServing(key: ProductServing.customPrefix + name, quantity: 1, grams: mass)
        }
        return ProductServing(key: id, quantity: 1, grams: mass)
    }

    static func fields(for product: Product) -> [ServingField] {
        var fields: [ServingField] = []
        for serving in [product.serving].compactMap({ $0 }) + (product.servings ?? []) {
            let key = ["each", "whole"].contains(serving.key) ? "piece" : serving.key
            guard keys.contains(key) || serving.customName != nil, !fields.contains(where: { $0.id == key }),
                  let mass = serving.gramsPerUnit else { continue }
            fields.append(ServingField(id: key, grams: mass.formatted(.number.grouping(.never)), customName: serving.customName))
        }
        return fields
    }
}
