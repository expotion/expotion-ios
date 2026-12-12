import Foundation

struct PortionSelection {
    var grams: String
    var selectedServing: ProductServing?
    var detailedServing: ProductServing?
    var detailedServings: [ProductServing] = []

    var amount: Double? {
        guard let entered = foodNumber(grams), entered > 0 else { return nil }
        return finiteValue(entered * (selectedServing?.gramsPerUnit ?? 1))
    }

    func options(for product: Product) -> [ProductServing] {
        let defaultServing = product.defaultServing ?? detailedServing
        let options = [defaultServing].compactMap { $0 } + (product.servings ?? []) + detailedServings
        var accepted: [ProductServing] = []
        for option in options where option.key != "gram" && option.gramsPerUnit != nil {
            if !accepted.contains(where: { $0.key == option.key && $0.gramsPerUnit == option.gramsPerUnit }) {
                accepted.append(option)
            }
        }
        return accepted
    }

    mutating func applyServing(_ serving: ProductServing?) {
        guard selectedServing != serving else { return }
        let actual = amount
        selectedServing = serving
        if let actual {
            grams = formatServingNumber(actual / (serving?.gramsPerUnit ?? 1))
        } else if let serving {
            grams = formatServingNumber(serving.quantity)
        }
    }

    mutating func resetServing() {
        if let actual = amount { grams = formatServingNumber(actual) }
        selectedServing = nil
        detailedServing = nil
        detailedServings = []
    }
}
