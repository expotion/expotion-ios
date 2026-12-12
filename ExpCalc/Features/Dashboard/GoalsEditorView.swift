import ExpotionDesign
import SwiftUI

struct GoalsEditorView: View {
    let writer: any DashboardGoalsWriting
    let onSaved: (Goals) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var model: GoalsEditorModel
    @State private var showsModeOptions = false
    @FocusState private var focusedField: GoalField?

    private enum GoalField: Hashable { case calories, protein, fat, carbs }

    init(writer: any DashboardGoalsWriting, goals: Goals, onSaved: @escaping (Goals) -> Void) {
        self.writer = writer
        self.onSaved = onSaved
        _model = State(initialValue: GoalsEditorModel(goals: goals))
    }

    var body: some View {
        @Bindable var model = model
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    DashboardEditorHeading(title: "Цели", subtitle: "Новые нормы КБЖУ и режим применяются сразу к сегодняшнему дню.")
                    field("Калории", unit: "ккал", value: $model.calories, focus: .calories, identifier: "goals.calories")
                    field("Белки", value: $model.protein, focus: .protein)
                    field("Жиры", value: $model.fat, focus: .fat)
                    field("Углеводы", value: $model.carbs, focus: .carbs)
                    modePicker
                    if focusedField == nil {
                        ExpPrimaryButton(title: "Сохранить", action: save)
                            .disabled(!model.canSave)
                    }
                }
                .overlayPreferenceValue(GoalModeAnchor.self) { anchor in
                    if showsModeOptions, let anchor {
                        GeometryReader { geometry in
                            let row = geometry[anchor]
                            let width = min(250, row.width - 14)
                            ZStack(alignment: .topLeading) {
                                Color.clear.contentShape(Rectangle())
                                    .onTapGesture { showsModeOptions = false }
                                modeOptions
                                    .frame(width: width)
                                    .frame(height: max(0, row.maxY - 8), alignment: .bottom)
                                    .offset(x: row.maxX - width - 14)
                            }
                        }
                    }
                }
                .dashboardEditorLayout()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(weightCanvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть", systemImage: "xmark") { dismiss() }
                        .tint(.primary)
                        .disabled(model.saving)
                }
                if focusedField != nil {
                    ToolbarItem(placement: .confirmationAction) { compactSaveButton }
                }
            }
            .submitLabel(.return)
            .onSubmit(save)
        }
        .interactiveDismissDisabled(model.saving)
        .alert("Не удалось сохранить цель", isPresented: Binding(
            get: { model.issue != nil },
            set: { if !$0 { model.issue = nil } }
        )) {
            Button("Закрыть", role: .cancel) {}
        } message: {
            Text(model.issue ?? "")
        }
    }

    private var compactSaveButton: some View {
        Button(action: save) {
            Text("Сохранить")
                .expFont(.headline, weight: .semibold)
                .foregroundStyle(model.canSave ? Color.primary : Color.secondary)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(ExpCalcStyle.surface, in: Capsule())
                .overlay { Capsule().strokeBorder(Color.primary.opacity(0.12)) }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!model.canSave)
    }

    private var modePicker: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button {
                focusedField = nil
                showsModeOptions.toggle()
            } label: {
                HStack {
                    Text("Режим").expFont(.body, weight: .medium)
                    Spacer(minLength: 8)
                    Text(modeTitle(model.mode)).expFont(.body)
                    ExpSymbol(showsModeOptions ? "chevron.up" : "chevron.down", size: 12, weight: .semibold)
                }
                .expInputSurface()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Режим цели")
            .accessibilityValue(modeTitle(model.mode))
            .accessibilityIdentifier("goals.mode")

            .anchorPreference(key: GoalModeAnchor.self, value: .bounds) { $0 }

            Text(model.mode == .gain
                 ? "Сверх нормы появится более толстая линия того же цвета."
                 : "Превышение нормы КБЖУ отмечается красным.")
                .expFont(.footnote)
                .foregroundStyle(.secondary)
        }
        .disabled(model.saving)
    }

    private var modeOptions: some View {
        VStack(spacing: 0) {
            modeOption(.lose)
            modeOption(.maintain)
            modeOption(.gain)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(ExpCalcStyle.surface, in: .rect(cornerRadius: 32))
        .overlay {
            RoundedRectangle(cornerRadius: 32)
                .strokeBorder(Color.primary.opacity(0.12))
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .accessibilityAction(.escape) { showsModeOptions = false }
    }

    private func modeOption(_ option: NutritionGoalMode) -> some View {
        Button {
            model.mode = option
            showsModeOptions = false
        } label: {
            HStack {
                ExpSymbol("checkmark")
                    .opacity(model.mode == option ? 1 : 0)
                    .frame(width: 20)
                    .accessibilityHidden(true)
                Text(modeTitle(option))
                Spacer(minLength: 0)
            }
            .expFont(.body)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(model.mode == option ? .isSelected : [])
    }

    private func modeTitle(_ mode: NutritionGoalMode) -> String {
        switch mode {
        case .lose: "Похудение"
        case .maintain: "Поддержание"
        case .gain: "Набор"
        }
    }

    private func field(_ name: String, unit: String = "г", value: Binding<String>, focus: GoalField, identifier: String? = nil) -> some View {
        DashboardNumberField(label: name, unit: unit) {
            TextField("0", text: value)
                .keyboardType(.numbersAndPunctuation)
                .focused($focusedField, equals: focus)
                .accessibilityLabel("\(name), \(unit)")
                .accessibilityIdentifier(identifier ?? name)
        }
    }

    private func save() {
        Task {
            if let saved = await model.save(to: writer) { onSaved(saved) }
        }
    }
}

private struct GoalModeAnchor: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

extension GoalsEditorView {
    init(api: APIClient, goals: Goals, onSaved: @escaping (Goals) -> Void) {
        self.init(writer: api.goalsRepository, goals: goals, onSaved: onSaved)
    }
}
