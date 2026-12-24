import ExpotionDesign
import SwiftUI

struct QuickPortionDraft {
    var input = ""
    var selected: ProductServing?
    var pending: SearchPortion?

    var grams: Double? {
        guard input.count <= 24, input.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," }),
              let value = foodNumber(input), value > 0 else { return nil }
        let mass = value * (selected?.gramsPerUnit ?? 1)
        return mass.isFinite && mass > 0 && mass <= 100_000 ? mass : nil
    }

    mutating func select(_ unit: ProductServing?) {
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
}

struct QuickPortion: View {
    let product: Product
    let api: APIClient
    let onAdd: (Double) -> Void
    @State private var draft: QuickPortionDraft

    init(product: Product, api: APIClient, portion: SearchPortion?, onAdd: @escaping (Double) -> Void) {
        self.product = product
        self.api = api
        self.onAdd = onAdd
        _draft = State(initialValue: portion?.draft(for: product) ?? QuickPortionDraft())
    }

    var body: some View {
        HStack(spacing: 10) {
            QuickPortionField(product: product, api: api, draft: $draft, onConfirm: onAdd)
                .padding(.horizontal, 12)
                .background(Color.primary.opacity(0.055), in: .rect(cornerRadius: ExpCalcStyle.smallCardRadius))
            ExpPrimaryButton(title: L("Добавить в список"), icon: "checkmark", iconOnly: true, diameter: 44) {
                if let grams = draft.grams { onAdd(grams) }
            }
            .disabled(draft.grams == nil)
            .accessibilityIdentifier("food.quick.add")
        }
    }
}

struct QuickPortionField: View {
    let product: Product
    let api: APIClient
    @Binding var draft: QuickPortionDraft
    var onConfirm: ((Double) -> Void)?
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

    var body: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 0) {
            layout {
                TextField(draft.selected == nil ? L("Граммы") : L("Количество"), text: $draft.input)
                    .keyboardType(.decimalPad)
                    .focused($focused)
                    .expFont(.body, weight: .medium)
                    .monospacedDigit()
                    .frame(minWidth: 68, minHeight: 44)
                    .accessibilityIdentifier("food.quick.amount")
                    .onSubmit {
                        focused = false
                        if let grams = draft.grams { onConfirm?(grams) }
                    }
                let units = options
                if units.isEmpty {
                    Text(L("г")).foregroundStyle(.secondary)
                } else {
                    unitMenu(units)
                }
            }
            if let pending = draft.pending, draft.input.isEmpty {
                Text(pending.hint).expFont(.caption).foregroundStyle(.secondary)
            }
        }
        .onChange(of: draft.input) { if !draft.input.isEmpty { draft.pending = nil } }
        .task(id: product.id) {
            await Task.yield()
            guard !Task.isCancelled else { return }
            details = nil
            if onConfirm != nil { focused = true }
            guard product.externalSource == "yazio", product.servings?.isEmpty != false,
                  let hydrated = try? await api.productRepository.productServingDetails(id: product.id),
                  !Task.isCancelled else { return }
            details = hydrated
            if let pending = draft.pending, draft.input.isEmpty, draft.selected == nil {
                draft = pending.draft(for: hydrated)
            }
        }
    }

    private func unitMenu(_ units: [ProductServing]) -> some View {
        Menu {
            Picker(L("Единица порции"), selection: Binding(get: { draft.selected }, set: { draft.select($0) })) {
                Text(L("Граммы")).tag(ProductServing?.none)
                ForEach(units, id: \.self) { unit in
                    Text(unit.unitLabel).tag(Optional(unit))
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(draft.selected?.unitLabel ?? L("г"))
                    .lineLimit(textSize.isAccessibilitySize ? nil : 2)
                    .minimumScaleFactor(0.85)
                ExpSymbol("chevron.up.chevron.down", size: 11, weight: .semibold)
            }
            .expFont(.subheadline, weight: .medium)
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .tint(.primary)
        .accessibilityLabel(L("Единица порции"))
        .accessibilityValue(draft.selected?.unitLabel ?? L("Граммы"))
        .accessibilityIdentifier("food.quick.unit")
    }
}
