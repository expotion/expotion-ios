import ExpotionDesign
import SwiftUI

struct GoalsEditorView: View {
    private let context: GoalContextStore
    private let writer: any DashboardGoalsWriting
    private let onSaved: (Goals) -> Void
    @Environment(\.featureAccess) private var features
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.expUsesLargeLayout) private var large
    @State private var model: GoalsEditorModel
    @State private var height: CGFloat
    @State private var narrow = false
    @FocusState private var focus: String?
    @AccessibilityFocusState(for: .voiceOver) private var headingFocused: Bool
    @State private var lastMeasurement: Weight?
    @State private var knowsMaintenance = false
    @State private var choosingActivity = false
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
                .padding(.horizontal, typeSize.isAccessibilitySize ? 10 : 20)
                .padding(.vertical, 19)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                    narrow = size.width < 356
                    height = ceil(size.height)
                }
                .background {
                    Color.clear.contentShape(Rectangle()).onTapGesture { focus = nil }
                }
                .disabled(model.saving)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.step) {
                focus = nil
                showInputHint = false
                showDetails = false
                choosingActivity = false
                reader.scrollTo("top", anchor: .top)
                headingFocused = true
            }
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
        .presentationDetents([typeSize.isAccessibilitySize ? .large : .height(height)])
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
        VStack(spacing: 6) {
            headerControls
            if typeSize.isAccessibilitySize && model.step != .welcome {
                stepTitle
            }
        }.id("top")
    }

    private var stepTitle: some View {
        Text(model.step == .parameters ? L("Параметры") : L("Цели на день"))
            .expFont(.title2, weight: .bold)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($headingFocused)
            .onTapGesture { focus = nil }
    }

    private var headerControls: some View {
        HStack {
            if model.step != .welcome && (model.onboarding || model.step == .parameters || model.calculated) {
                ExpIconButton(title: L("Назад"), icon: "chevron.left", size: large ? 44 : 38) {
                    if model.step == .parameters {
                        model.leaveParameters()
                        knowsMaintenance = !model.params.known.isEmpty
                    } else if model.calculated { model.openParameters() }
                    else { model.step = .welcome }
                }
            } else { Color.clear.frame(width: large ? 44 : 38, height: large ? 44 : 38) }
            Spacer()
            if model.step == .welcome {
                HStack(spacing: 5) {
                    Capsule().fill(green).frame(width: 20, height: 7)
                    ForEach(0..<2, id: \.self) { _ in Circle().fill(.quaternary).frame(width: 7, height: 7) }
                }.accessibilityHidden(true)
            } else if !typeSize.isAccessibilitySize {
                stepTitle
            }
            Spacer()
            ExpIconButton(title: L("Закрыть"), icon: "xmark", size: large ? 44 : 38) { dismiss() }
        }
    }

    private func modeTitle(_ mode: NutritionGoalMode) -> String {
        switch mode {
        case .lose: L("Похудение")
        case .maintain: L("Поддержание")
        case .gain: L("Набор")
        }
    }

    @ViewBuilder private var modePicker: some View {
        let selection = Binding(get: { model.mode }, set: { model.selectMode($0) })
        if large || narrow {
            ExpChoiceList(title: L("Цель"), options: NutritionGoalMode.allCases, selection: selection,
                          label: modeTitle, identifier: { "goals.mode." + $0.rawValue })
        } else {
            Picker(L("Цель"), selection: selection) {
                ForEach(NutritionGoalMode.allCases, id: \.self) { mode in
                    Text(modeTitle(mode)).tag(mode)
                }
            }.pickerStyle(.segmented).accessibilityIdentifier("goals.mode")
        }
    }

    @ViewBuilder private var welcome: some View {
        let side: CGFloat = large ? 100 : 166
        IllustrationSprite(art: .welcome).frame(width: side, height: side).padding(.top, -16)
        Text(L("Есть инфа?")).expFont(.title2, weight: .bold)
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($headingFocused)
        Text(L("Знаете свою дневную норму калорий, белков, жиров и углеводов? Введите её или рассчитайте вместе с нами."))
            .expFont(.subheadline).foregroundStyle(.secondary)
            .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .center)
        modePicker
        ExpPrimaryButton(title: L("Не знаю · Рассчитать")) { model.openParameters() }
            .accessibilityIdentifier("goals.calculate")
        secondaryButton(L("Знаю · Ввести вручную")) { model.manualEntry() }
            .accessibilityIdentifier("goals.manual")
    }

    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).expFont(.headline)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.vertical, large || narrow ? 12 : 0)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(green)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
    }

    @ViewBuilder private var parameters: some View {
        @Bindable var model = model
        if typeSize.isAccessibilitySize {
            ExpChoiceList(title: L("Пол"), options: [false, true], selection: $model.params.female,
                          label: { $0 ? L("Женский") : L("Мужской") },
                          identifier: { $0 ? "goals.sex.female" : "goals.sex.male" })
        } else {
            Picker(L("Пол"), selection: $model.params.female) {
                Text(L("Мужской")).tag(false)
                Text(L("Женский")).tag(true)
            }.pickerStyle(.segmented)
        }
        VStack(spacing: 0) {
            row(L("Рост"), L("см"), "height", $model.params.height, "100–250")
            Divider().padding(.horizontal, 14)
            row(L("Возраст"), L("лет"), "age", $model.params.age, "10–99")
            Divider().padding(.horizontal, 14)
            row(L("Вес сейчас"), L("кг"), "weight", $model.params.weight, model.params.growing ? "15–300" : "30–300")
        }.expCard(padding: 2, horizontalPadding: 0, radius: 17)
        if typeSize.isAccessibilitySize {
            DisclosureGroup(isExpanded: $choosingActivity) {
                ExpChoiceList(title: L("Активность"), options: GoalEstimate.Activity.allCases,
                              selection: Binding(get: { model.params.activity }, set: {
                                  model.params.activity = $0
                                  choosingActivity = false
                              }), label: { $0.title + "\n" + $0.detail })
            } label: {
                activityLabel
            }
            .expCard(padding: 12, radius: 17)
            .tint(green)
        } else {
            Menu {
                Picker(L("Активность"), selection: $model.params.activity) {
                    ForEach(GoalEstimate.Activity.allCases, id: \.self) { level in
                        Text(level.title + " · " + level.detail).tag(level)
                    }
                }
            } label: {
                HStack {
                    activityLabel
                    Spacer()
                    ExpSymbol("chevron.up.chevron.down", size: 14)
                }.expCard(padding: 13, radius: 17)
            }.tint(.primary)
        }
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

    private var activityLabel: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(model.params.activity.title).expFont(.body, weight: .medium)
            Text(model.params.activity.detail).expFont(.caption).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ title: String, _ unit: String, _ id: String, _ value: Binding<String>, _ placeholder: String) -> some View {
        let stacked = typeSize.isAccessibilitySize || narrow || (large && (id == "target" || id == "known"))
        let separatePrompt = stacked && id == "target"
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 7))
        return layout {
            Text(title).fixedSize(horizontal: false, vertical: true).layoutPriority(1)
                .accessibilityHidden(true)
            if separatePrompt {
                Text(placeholder).expFont(.caption).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            HStack(spacing: 7) {
                TextField(separatePrompt ? "" : placeholder, text: value)
                    .keyboardType(id == "age" || id == "known" ? .numberPad : .decimalPad)
                    .focused($focus, equals: id).multilineTextAlignment(.trailing)
                    .foregroundStyle(id == "target" ? green : Color.primary)
                    .frame(minHeight: stacked ? 44 : 0)
                    .accessibilityLabel(([title, unit] + (separatePrompt ? [placeholder] : [])).joined(separator: ", "))
                    .accessibilityIdentifier("goals." + id)
                Text(unit).foregroundStyle(.secondary).fixedSize()
                    .accessibilityHidden(true)
            }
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
        calorieEditor
        if model.hasPace, let base = model.maintenance {
            Button { showDetails.toggle() } label: {
                Label(L("Поддержание %@ ккал", base.formatted()), systemImage: "info.circle")
                    .expFont(.footnote, weight: .medium)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: large ? 44 : 0)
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

    @ViewBuilder private var calorieEditor: some View {
        let label = Text(L("ккал в день")).expFont(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
        if large {
            VStack(spacing: 2) {
                amount(.calories)
                HStack {
                    label
                    ExpSymbol("pencil", size: 19).accessibilityHidden(true)
                }
            }
            .expCard(padding: 12, radius: 20)
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(green, lineWidth: 3).allowsHitTesting(false) }
            .contentShape(Rectangle())
            .onTapGesture { focus = "calories" }
        } else {
            ZStack(alignment: .bottomTrailing) {
                VStack(spacing: 2) {
                    amount(.calories)
                    label
                }
                .frame(width: 126, height: 126)
                .background(ExpCalcStyle.surface, in: Circle())
                .overlay(Circle().strokeBorder(green, lineWidth: 8).allowsHitTesting(false))
                ExpIconButton(title: L("Изменить калории"), icon: "pencil", size: 34) { focus = "calories" }
            }
        }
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
            .expFont(field == .calories ? .largeTitle : .body, weight: .bold)
            .monospacedDigit()
            .multilineTextAlignment(field != .calories && stackedMacros ? .trailing : .center)
            .foregroundStyle(model.derived == field ? green : Color.primary)
            .frame(maxWidth: field == .calories && !large ? 101 : .infinity, minHeight: stackedMacros ? 44 : 32)
            .accessibilityLabel(field.title + ", " + (field == .calories ? L("ккал в день") : L("г")))
            .accessibilityIdentifier("goals." + field.rawValue)
    }

    private var stackedMacros: Bool { large || narrow }

    private var nutrients: some View {
        let layout = stackedMacros ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 4))
        return VStack(spacing: 8) {
            layout {
                macro(.protein, green)
                if stackedMacros { Divider() }
                macro(.fat, .orange)
                if stackedMacros { Divider() }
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
                .accessibilityHidden(true)
        }.expCard(padding: 12, radius: 17)
    }

    private func macro(_ field: GoalsEditorModel.Field, _ color: Color) -> some View {
        VStack(alignment: stackedMacros ? .leading : .center, spacing: 2) {
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(field.title).fixedSize(horizontal: false, vertical: true)
            }.foregroundStyle(.secondary).expFont(.caption)
                .accessibilityHidden(true)
            HStack(spacing: 0) {
                amount(field)
                Text(L("г")).expFont(.caption).foregroundStyle(.secondary).fixedSize()
                    .padding(.leading, stackedMacros ? 7 : 0)
                    .accessibilityHidden(true)
            }
        }.frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { focus = field.rawValue }
    }
}
