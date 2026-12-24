import ExpotionDesign
import SwiftUI

struct GoalsEditorView: View {
    private let context: GoalContextStore
    private let writer: any DashboardGoalsWriting
    private let onSaved: (Goals) -> Void
    @Environment(\.featureAccess) private var features
    @Environment(\.dismiss) private var dismiss
    @State private var model: GoalsEditorModel
    @State private var height: CGFloat
    @FocusState private var focus: String?
    @State private var lastMeasurement: Weight?
    @State private var knowsMaintenance = false
    @State private var showInputHint = false
    @State private var showDetails = false
    @State private var trackingPace = false
    @State private var settledWarning: String?
    @State private var settledProtein: String?
    @State private var settledTarget: String?
    private let green = ExpCalcStyle.green

    init(api: APIClient, goals: Goals, onboarding: Bool, onSaved: @escaping (Goals) -> Void) {
        context = GoalContextStore(api: api)
        writer = api.goalsRepository
        self.onSaved = onSaved
        _model = State(initialValue: GoalsEditorModel(goals: goals, onboarding: onboarding))
        _height = State(initialValue: onboarding ? 555 : 490)
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 14) {
                    header
                    switch model.step {
                    case .welcome: welcome
                    case .parameters: parameters
                    case .editor: editor
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 19)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { height = $0 }
                .background {
                    Color.clear.contentShape(Rectangle()).onTapGesture { focus = nil }
                }
                .disabled(model.saving)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.step) { focus = nil; showInputHint = false; showDetails = false; reader.scrollTo("top", anchor: .top) }
        }
        .task {
            if let stored = context.load() {
                model.params = stored.params
                model.restorePace()
                refreshAdvice()
                knowsMaintenance = !stored.params.known.isEmpty
                lastMeasurement = stored.lastMeasurement
            }
            let startingWeight = model.params.weight
            guard features.weight, let reading = await context.latestMeasurement(), reading != lastMeasurement else { return }
            lastMeasurement = reading
            if model.params.weight == startingWeight, focus != "weight", !model.calculated && !model.saving {
                model.params.weight = GoalsEditorModel.text(reading.kg)
                model.restorePace()
            }
        }
        .onChange(of: model.params.weight) { model.weightDidChange() }
        .task(id: trackingPace ? nil : model.editRevision) {
            guard !trackingPace, model.editRevision > 0 else { return }
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
            guard !Task.isCancelled, !trackingPace, model.step == .editor else { return }
            model.settleEdits()
            refreshAdvice()
        }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(ExpCalcStyle.canvas)
        .interactiveDismissDisabled(model.saving)
        .alert(L("Не удалось сохранить цель"), isPresented: Binding(
            get: { model.issue != nil }, set: { if !$0 { model.issue = nil } }
        )) {
            Button(L("Закрыть"), role: .cancel) {}
        } message: { Text(model.issue ?? "") }
    }

    // Keep the sheet height stable while typing or dragging the slider.
    private func refreshAdvice() {
        settledWarning = model.warning
        settledProtein = model.proteinMessage
        settledTarget = model.targetIssue
    }

    private var header: some View {
        HStack {
            if model.step != .welcome && (model.onboarding || model.step == .parameters || model.calculated) {
                ExpIconButton(title: L("Назад"), icon: "chevron.left", size: 38) {
                    if model.step == .parameters {
                        model.leaveParameters()
                        knowsMaintenance = !model.params.known.isEmpty
                    } else if model.calculated { model.openParameters() }
                    else { model.step = .welcome }
                }
            } else { Color.clear.frame(width: 38, height: 38) }
            Spacer()
            if model.step == .welcome {
                HStack(spacing: 5) {
                    Capsule().fill(green).frame(width: 20, height: 7)
                    ForEach(0..<2, id: \.self) { _ in Circle().fill(.quaternary).frame(width: 7, height: 7) }
                }
            } else {
                Text(model.step == .parameters ? L("Параметры") : L("Цели на день"))
                    .expFont(.title2, weight: .bold).accessibilityAddTraits(.isHeader)
                    .onTapGesture { focus = nil }
            }
            Spacer()
            ExpIconButton(title: L("Закрыть"), icon: "xmark", size: 38) { dismiss() }
        }.id("top")
    }

    private var modePicker: some View {
        Picker(L("Цель"), selection: Binding(get: { model.mode }, set: { model.selectMode($0) })) {
            Text(L("Похудение")).tag(NutritionGoalMode.lose)
            Text(L("Поддержание")).tag(NutritionGoalMode.maintain)
            Text(L("Набор")).tag(NutritionGoalMode.gain)
        }.pickerStyle(.segmented).accessibilityIdentifier("goals.mode")
    }

    @ViewBuilder private var welcome: some View {
        IllustrationSprite(art: .welcome).frame(width: 166, height: 166).padding(.top, -16)
        Text(L("Есть инфа?")).expFont(.title2, weight: .bold)
        Text(L("Знаете свою дневную норму калорий, белков, жиров и углеводов? Введите её или рассчитайте вместе с нами."))
            .expFont(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        modePicker
        ExpPrimaryButton(title: L("Не знаю · Рассчитать")) { model.openParameters() }
            .accessibilityIdentifier("goals.calculate")
        secondaryButton(L("Знаю · Ввести вручную")) { model.manualEntry() }
            .accessibilityIdentifier("goals.manual")
    }

    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).expFont(.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Capsule())
        }.buttonStyle(.plain).foregroundStyle(green)
            .glassEffect(.regular.interactive(), in: .capsule)
    }

    @ViewBuilder private var parameters: some View {
        @Bindable var model = model
        Picker(L("Пол"), selection: $model.params.female) {
            Text(L("Мужской")).tag(false)
            Text(L("Женский")).tag(true)
        }.pickerStyle(.segmented)
        VStack(spacing: 0) {
            row(L("Рост"), L("см"), "height", $model.params.height, "100–250")
            Divider().padding(.horizontal, 14)
            row(L("Возраст"), L("лет"), "age", $model.params.age, "10–99")
            Divider().padding(.horizontal, 14)
            row(L("Вес сейчас"), L("кг"), "weight", $model.params.weight, model.params.growing ? "15–300" : "30–300")
        }.expCard(padding: 2, horizontalPadding: 0, radius: 17)
        Menu {
            Picker(L("Активность"), selection: $model.params.activity) {
                ForEach(GoalEstimate.Activity.allCases, id: \.self) { level in
                    Text(level.title + " · " + level.detail).tag(level)
                }
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.params.activity.title).expFont(.body, weight: .medium)
                    Text(model.params.activity.detail).expFont(.caption).foregroundStyle(.secondary)
                }.multilineTextAlignment(.leading)
                Spacer()
                ExpSymbol("chevron.up.chevron.down", size: 14)
            }.expCard(padding: 13, radius: 17)
        }.tint(.primary)
        VStack(spacing: 0) {
            Toggle(isOn: $knowsMaintenance) {
                Text(L("Знаю свою норму поддержания"))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 10)
            }
            .tint(green).expFont(.body)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .accessibilityIdentifier("goals.knowsMaintenance")
            .onChange(of: knowsMaintenance) {
                if !knowsMaintenance {
                    model.params.known = ""
                    if focus == "known" { focus = nil }
                }
            }
            if knowsMaintenance {
                Divider().padding(.horizontal, 14)
                row(L("Поддержание"), L("ккал"), "known", $model.params.known, model.params.predicted.map(String.init) ?? L("Авто"))
            }
        }.expCard(padding: 2, horizontalPadding: 0, radius: 17)
        if model.params.growing {
            Text(L("В 10–18 лет учитываем рост организма. Изменение веса обсудите с педиатром."))
                .expFont(.footnote).foregroundStyle(.secondary)
        } else {
            Text(L("Расчёт не подходит при беременности и грудном вскармливании."))
                .expFont(.footnote).foregroundStyle(.secondary)
        }
        if showInputHint, let hint = model.params.inputHint {
            Text(hint).expFont(.footnote).foregroundStyle(.secondary)
        }
        ExpPrimaryButton(title: L("Рассчитать цель")) {
            focus = nil
            showInputHint = true
            model.calculate()
        }.accessibilityIdentifier("goals.next")
    }

    private func row(_ title: String, _ unit: String, _ id: String, _ value: Binding<String>, _ placeholder: String) -> some View {
        HStack(spacing: 7) {
            Text(title).fixedSize(horizontal: false, vertical: true).layoutPriority(1)
            TextField(placeholder, text: value)
                .keyboardType(id == "age" || id == "known" ? .numberPad : .decimalPad)
                .focused($focus, equals: id).multilineTextAlignment(.trailing)
                .foregroundStyle(id == "target" ? green : Color.primary)
                .accessibilityLabel(title).accessibilityIdentifier("goals." + id)
            Text(unit).foregroundStyle(.secondary)
        }
        .expFont(.body)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(Rectangle())
        .onTapGesture { focus = id }
    }

    @ViewBuilder private var editor: some View {
        @Bindable var model = model
        modePicker.onAppear { refreshAdvice() }
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 2) {
                amount(.calories)
                Text(L("ккал в день")).expFont(.caption).foregroundStyle(.secondary)
            }
            .frame(width: 126, height: 126)
            .background(ExpCalcStyle.surface, in: Circle())
            .overlay(Circle().strokeBorder(green, lineWidth: 8).allowsHitTesting(false))
            ExpIconButton(title: L("Изменить калории"), icon: "pencil", size: 34) { focus = "calories" }
        }
        if model.hasPace, let base = model.maintenance {
            Button { showDetails.toggle() } label: {
                Label(L("Поддержание %@ ккал", base.formatted()), systemImage: "info.circle")
                    .expFont(.footnote, weight: .medium)
            }.tint(green)
            if showDetails {
                Text(model.params.growing ? L("Оценка потребности в энергии с учётом роста по формулам DRI 2023 или введённая вами норма.") : L("Оценка по Миффлину — Сан Жеору или введённое вами поддержание. Для плана используем приближение 7 700 ккал/кг. Зоны условны, результат зависит от динамики веса."))
                    .expFont(.caption).foregroundStyle(.secondary)
            }
        }
        nutrients
        if let pace = model.pace {
            VStack(spacing: 0) {
                if !model.params.growing {
                    row(L("Цель по весу"), L("кг"), "target", $model.target, L("Необязательно"))
                    Divider().padding(.horizontal, 14)
                }
                GoalPaceView(pace: pace, planOnly: model.params.growing || model.maintenance == nil, tracking: $trackingPace) { position in
                    model.moveSlider(to: position)
                }
                .padding(.horizontal, 14)
            }.expCard(padding: 2, horizontalPadding: 0, radius: 17)
            if let message = settledTarget { advisory(message) }
            if !model.params.growing, let message = settledProtein {
                Text(message).expFont(.footnote).foregroundStyle(.secondary)
            }
        }
        if let warning = settledWarning {
            advisory(warning).accessibilityElement(children: .combine).accessibilityIdentifier("goals.warning")
        }
        ExpPrimaryButton(title: model.onboarding ? L("Установить цель") : L("Сохранить")) {
            focus = nil
            Task {
                if let saved = await model.save(to: writer) {
                    context.save(model.params, lastMeasurement: lastMeasurement)
                    onSaved(saved)
                }
            }
        }.disabled(!model.canSave).accessibilityIdentifier("goals.save")
        secondaryButton(model.hasPace ? L("Изменить рост и вес") : L("Рассчитать цель")) {
            model.openParameters()
        }.accessibilityIdentifier("goals.parameters")
    }

    private func advisory(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red).accessibilityHidden(true)
            Text(message).expFont(.footnote).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.red.opacity(0.08), in: .rect(cornerRadius: 15))
    }

    private func amount(_ field: GoalsEditorModel.Field) -> some View {
        TextField("0", text: Binding(get: { model[field] }, set: { model.edit(field, $0) }))
            .keyboardType(field == .calories ? .numberPad : .decimalPad)
            .focused($focus, equals: field.rawValue)
            .font(.system(size: field == .calories ? 31 : 18, weight: .bold))
            .minimumScaleFactor(0.55).monospacedDigit().multilineTextAlignment(.center)
            .foregroundStyle(model.derived == field ? green : Color.primary)
            .frame(maxWidth: field == .calories ? 101 : .infinity, minHeight: 32)
            .accessibilityLabel(field.title).accessibilityIdentifier("goals." + field.rawValue)
    }

    private var nutrients: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                macro(.protein, green)
                macro(.fat, .orange)
                macro(.carbs, .purple)
            }
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ForEach([GoalsEditorModel.Field.protein, .fat, .carbs], id: \.self) { field in
                        Rectangle().fill(field == .protein ? green : field == .fat ? Color.orange : Color.purple)
                            .frame(width: geo.size.width * model.fraction(field))
                    }
                }
            }.frame(height: 6).background(.quaternary).clipShape(Capsule())
        }.expCard(padding: 12, radius: 17)
    }

    private func macro(_ field: GoalsEditorModel.Field, _ color: Color) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(field.title).lineLimit(1).minimumScaleFactor(0.72)
            }.foregroundStyle(.secondary).expFont(.caption)
            HStack(spacing: 0) {
                amount(field)
                Text(L("г")).expFont(.caption).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity)
    }
}
