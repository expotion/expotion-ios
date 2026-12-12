import ExpotionDesign
import SwiftUI

struct QuickPortion: View {
    let product: Product
    let api: APIClient
    let onAdd: (Double) -> Void

    @State private var input = ""
    @State private var selected: ProductServing?
    @State private var details: Product?
    @FocusState private var focused: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    private var options: [ProductServing] {
        let defaults = [product.defaultServing, details?.defaultServing].compactMap { $0 }
        let units = defaults + (product.servings ?? []) + (details?.servings ?? [])
        var seen = Set<String>()
        return units.filter { unit in
            guard unit.key != "gram", let mass = unit.gramsPerUnit, mass <= 100_000 else { return false }
            return seen.insert(unit.unitLabel).inserted
        }
    }

    private var grams: Double? {
        guard input.count <= 24, input.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," }),
              let value = foodNumber(input), value > 0 else { return nil }
        let mass = value * (selected?.gramsPerUnit ?? 1)
        return mass.isFinite && mass > 0 && mass <= 100_000 ? mass : nil
    }

    var body: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 8))
        HStack(spacing: 10) {
            layout {
                TextField(selected == nil ? "Граммы" : "Количество", text: $input)
                    .keyboardType(.decimalPad)
                    .focused($focused)
                    .expFont(.body, weight: .medium)
                    .monospacedDigit()
                    .frame(minWidth: 68, minHeight: 44)
                    .accessibilityIdentifier("food.quick.amount")
                    .onSubmit(confirm)
                let units = options
                if units.isEmpty {
                    Text("г").foregroundStyle(.secondary)
                } else {
                    unitMenu(units)
                }
            }
            .padding(.horizontal, 12)
            .background(Color.primary.opacity(0.055), in: .rect(cornerRadius: ExpCalcStyle.smallCardRadius))

            ExpPrimaryButton(title: "Добавить в список", icon: "checkmark", iconOnly: true, diameter: 44, action: confirm)
                .disabled(grams == nil)
                .accessibilityIdentifier("food.quick.add")
        }
        .task(id: product.id) {
            await Task.yield()
            guard !Task.isCancelled else { return }
            focused = true
            guard product.externalSource == "yazio", product.servings?.isEmpty != false,
                  let hydrated = try? await api.productRepository.productServingDetails(id: product.id),
                  !Task.isCancelled else { return }
            details = hydrated
        }
    }

    private func unitMenu(_ units: [ProductServing]) -> some View {
        Menu {
            Picker("Единица порции", selection: Binding(get: { selected }, set: select)) {
                Text("Граммы").tag(ProductServing?.none)
                ForEach(units, id: \.self) { unit in
                    Text(unit.unitLabel).tag(Optional(unit))
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(selected?.unitLabel ?? "г")
                    .lineLimit(textSize.isAccessibilitySize ? nil : 2)
                    .minimumScaleFactor(0.85)
                ExpSymbol("chevron.up.chevron.down", size: 11, weight: .semibold)
            }
            .expFont(.subheadline, weight: .medium)
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .tint(.primary)
        .accessibilityLabel("Единица порции")
        .accessibilityValue(selected?.unitLabel ?? "Граммы")
        .accessibilityIdentifier("food.quick.unit")
    }

    private func select(_ unit: ProductServing?) {
        guard selected != unit else { return }
        let previous = grams
        selected = unit
        if let previous {
            let count = previous / (unit?.gramsPerUnit ?? 1)
            input = count.formatted(.number.grouping(.never).precision(.fractionLength(0...6)))
        } else if input.isEmpty, unit != nil {
            input = "1"
        }
    }

    private func confirm() {
        guard let grams else { return }
        focused = false
        onAdd(grams)
    }
}
