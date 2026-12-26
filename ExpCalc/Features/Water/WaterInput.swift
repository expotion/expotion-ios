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
                HStack {
                    Text(mode.title).expFont(.title2, weight: .semibold).accessibilityAddTraits(.isHeader)
                    Spacer()
                    ExpIconButton(title: L("Закрыть"), icon: "xmark") { dismiss() }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("Объём, мл")).expFont(.subheadline).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField(L("Объём, мл"), text: $amount, prompt: Text("0"))
                        .keyboardType(.numberPad)
                        .expInputSurface()
                        .accessibilityIdentifier("water.amount")
                }
                if mode == .entry {
                    DatePicker(L("Время добавления"), selection: $time, displayedComponents: .hourAndMinute)
                        .expFont(.body)
                        .accessibilityIdentifier("water.time")
                }
                if failed {
                    Text(L("Не удалось сохранить запись.")).expFont(.footnote).foregroundStyle(.red)
                }
                Button(action: save) {
                    Text(L("Сохранить")).frame(maxWidth: .infinity, minHeight: 36)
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

    private func save() {
        guard let milliliters else { return }
        if onSave(milliliters, time) { dismiss() }
        else { failed = true }
    }
}
