import ExpotionDesign
import SwiftUI

enum WaterEditor: String, Identifiable {
    case entry, goal

    var id: Self { self }
    var title: String { self == .entry ? L("Добавить воду") : L("Цель по воде") }
}

struct WaterInput: View {
    let mode: WaterEditor
    let onSave: (Int, Date) -> Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.expUsesLargeLayout) private var large
    @State private var amount: String
    @State private var time = Date.now
    @State private var failed = false

    init(mode: WaterEditor, goal: Int, onSave: @escaping (Int, Date) -> Bool) {
        self.mode = mode
        self.onSave = onSave
        _amount = State(initialValue: mode == .goal ? String(goal) : "")
    }

    private var milliliters: Int? {
        WaterVolume.parse(amount)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    if large { Spacer() } else { heading }
                    ExpIconButton(title: L("Закрыть"), icon: "xmark") { dismiss() }
                }
                if large { heading }
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("Объём, мл")).expFont(.subheadline).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField(L("Объём, мл"), text: $amount, prompt: Text("0"))
                        .keyboardType(.numberPad)
                        .expInputSurface()
                        .accessibilityLabel(L("Объём, мл"))
                        .accessibilityIdentifier("water.amount")
                }
                if mode == .entry {
                    MeasurementDatePicker(L("Время добавления"), selection: $time, displayedComponents: .hourAndMinute)
                        .expFont(.body)
                        .accessibilityIdentifier("water.time")
                }
                if failed {
                    Text(L("Не удалось сохранить запись.")).expFont(.footnote).foregroundStyle(.red)
                }
                Button(action: save) {
                    Text(L("Сохранить"))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glassProminent)
                .tint(.primary)
                .disabled(milliliters == nil)
                .accessibilityIdentifier("water.save")
            }
            .padding(18)
        }
        .submitLabel(.return)
        .onSubmit(save)
        .scrollDismissesKeyboard(.interactively)
    }

    private var heading: some View {
        Text(mode.title)
            .expFont(.title2, weight: .semibold)
            .accessibilityAddTraits(.isHeader)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private func save() {
        guard let milliliters else { return }
        if onSave(milliliters, time) { dismiss() }
        else { failed = true }
    }
}
