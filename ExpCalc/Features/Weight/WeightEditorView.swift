import ExpotionDesign
import SwiftUI

struct WeightEditorView: View {
    @Environment(\.featureAccess) private var features
    private var isProMode: Bool { features.expert }
    private let weights: any WeightReading & WeightWriting
    private let onSaved: () -> Void
    private let didSave: ((Weight) -> Void)?
    @State private var model: WeightEditorModel
    @State private var showsCalendar = false
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    init(weights: any WeightReading & WeightWriting, day: Date, editing: Weight? = nil,
         didSave: ((Weight) -> Void)? = nil, onSaved: @escaping () -> Void) {
        self.weights = weights
        self.onSaved = onSaved
        self.didSave = didSave
        _model = State(initialValue: WeightEditorModel(day: day, editing: editing))
    }

    var body: some View {
        @Bindable var model = model
        let recordForDate = model.record(expert: isProMode)
        let editing = model.editing
        let saving = model.saving
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top) {
                        DashboardEditorHeading(title: recordForDate == nil ? L("Добавить вес") : L("Обновить вес"), subtitle: L("Запись веса"))
                        Spacer()
                        ExpIconButton(title: L("Закрыть"), icon: "xmark", color: .primary) { dismiss() }
                            .disabled(saving)
                    }
                    DashboardNumberField(label: L("Вес"), unit: L("кг")) {
                        TextField("0", text: Binding(
                            get: { model.kilograms(expert: isProMode) },
                            set: { model.update($0) }
                        ))
                            .keyboardType(.decimalPad)
                            .focused($focused)
                            .disabled(saving)
                            .accessibilityLabel(L("Вес в килограммах"))
                            .accessibilityIdentifier("weight.kg")
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        Text(L("Дата")).expFont(.subheadline, weight: .medium).foregroundStyle(.secondary)
                        Button {
                            focused = false
                            showsCalendar = true
                        } label: {
                            HStack(spacing: 10) {
                                ExpSymbol("calendar").foregroundStyle(ExpCalcStyle.green)
                                Text(model.date.formatted(.dateTime.day().month(.wide).year().locale(weightLocale)))
                                    .foregroundStyle(.primary)
                                Spacer()
                                ExpSymbol("chevron.down", size: 12, weight: .semibold)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .expInputSurface()
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(saving || editing != nil)
                        .accessibilityIdentifier("weight.openCalendar")
                    }
                    if let editing {
                        if let time = editing.time { LabeledContent(L("Время замера"), value: time) }
                    } else if isProMode {
                        DatePicker(L("Время замера"), selection: $model.time, displayedComponents: .hourAndMinute)
                            .accessibilityIdentifier("weight.time")
                            .disabled(saving)
                    }
                    if let issue = model.issue { Text(issue).foregroundStyle(.red) }
                    ExpPrimaryButton(
                        title: saving ? L("Сохраняю…") : recordForDate == nil ? L("Сохранить") : L("Обновить запись"),
                        action: save
                    )
                        .disabled(!model.canSave(expert: isProMode))
                }
                .dashboardEditorLayout()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(weightCanvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .submitLabel(.return)
            .onSubmit(save)
        }
        .sheet(isPresented: $showsCalendar) {
            DiaryCalendarSheet(day: $model.date) { showsCalendar = false }
        }
        .task {
            focused = true
            await model.load(from: weights, expert: isProMode)
        }
        .interactiveDismissDisabled(saving)
    }

    private func save() {
        Task {
            if let saved = await model.save(to: weights, expert: isProMode) {
                didSave?(saved)
                onSaved()
            }
        }
    }
}

extension WeightEditorView {
    init(api: APIClient, day: Date, editing: Weight? = nil, didSave: ((Weight) -> Void)? = nil,
         onSaved: @escaping () -> Void) {
        self.init(weights: api.weightRepository, day: day, editing: editing, didSave: didSave, onSaved: onSaved)
    }
}
