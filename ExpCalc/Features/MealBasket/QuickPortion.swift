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
    @Environment(\.expUsesLargeLayout) private var large

    init(product: Product, api: APIClient, portion: SearchPortion?, onAdd: @escaping (Double) -> Void) {
        self.product = product
        self.api = api
        self.onAdd = onAdd
        _draft = State(initialValue: portion?.draft(for: product) ?? QuickPortionDraft())
    }

    var body: some View {
        HStack(alignment: large ? .top : .center, spacing: 10) {
            QuickPortionField(product: product, api: api, draft: $draft, onConfirm: onAdd)
                .padding(.horizontal, large ? 8 : 12)
                .padding(.vertical, large ? 6 : 0)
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
    @Environment(\.expUsesLargeLayout) private var large
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @AccessibilityFocusState(for: .voiceOver) private var amountFocused: Bool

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
        let units = options
        let label = draft.selected == nil ? L("Граммы") : L("Количество")
        let layout = large
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 0) {
            layout {
                TextField(label, text: $draft.input, prompt: Text(large ? "0" : label))
                    .keyboardType(.decimalPad)
                    .focused($focused)
                    .expFont(.body, weight: .medium)
                    .monospacedDigit()
                    .frame(minWidth: 68, maxWidth: .infinity, minHeight: 44)
                    .accessibilityLabel(label)
                    .accessibilityFocused($amountFocused)
                    .accessibilityIdentifier("food.quick.amount")
                    .onSubmit {
                        focused = false
                        if let grams = draft.grams { onConfirm?(grams) }
                    }
                if units.isEmpty {
                    Text(large ? label : L("г"))
                        .expFont(large ? .caption : .body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityHidden(true)
                } else {
                    unitMenu(units)
                }
            }
            if let pending = draft.pending, draft.input.isEmpty {
                Text(pending.hint).expFont(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: draft.input) { if !draft.input.isEmpty { draft.pending = nil } }
        .task(id: product.id) {
            await Task.yield()
            guard !Task.isCancelled else { return }
            details = nil
            if onConfirm != nil {
                if voiceOver { amountFocused = true } else { focused = true }
            }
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
                Text(draft.selected?.unitLabel ?? (large ? L("Граммы") : L("г")))
                    .multilineTextAlignment(large ? .leading : .trailing)
                    .fixedSize(horizontal: false, vertical: true)
                ExpSymbol("chevron.up.chevron.down", size: 11, weight: .semibold)
            }
            .expFont(.subheadline, weight: .medium)
            .frame(minWidth: 44, maxWidth: large ? .infinity : nil, minHeight: 44,
                   alignment: large ? .leading : .trailing)
            .contentShape(Rectangle())
        }
        .tint(.primary)
        .accessibilityLabel(L("Единица порции"))
        .accessibilityValue(draft.selected?.unitLabel ?? L("Граммы"))
        .accessibilityIdentifier("food.quick.unit")
    }
}
