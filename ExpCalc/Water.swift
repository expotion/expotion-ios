import SwiftUI

private struct WaterEntry: Codable, Identifiable {
    var id = UUID()
    let milliliters: Int
    let hour: Int
    let minute: Int

    var timeLabel: String {
        String(format: "%02d:%02d", hour, minute)
    }

    var minutesSinceMidnight: Int { hour * 60 + minute }
}

struct WaterTracker: View {
    let day: Date
    @AppStorage private var storedEntries: Data
    @AppStorage private var goal: Int
    @State private var showWater = false
    @State private var editor: WaterEditor?
    @State private var diaryEditor: WaterEditor?
    @State private var lastQuickEntry: WaterEntry?
    @State private var quickSaveFailed = false
    @Environment(\.dynamicTypeSize) private var textSize

    init(day: Date, userID: String?) {
        self.day = day
        let account = userID ?? "local"
        let key = "expcalc.water.\(account)"
        _goal = AppStorage(wrappedValue: 2_000, "\(key).goal")
        _storedEntries = AppStorage(wrappedValue: Data(), "\(key).entries.\(DiaryDay.key(day))")
    }

    private var entries: [WaterEntry] {
        (try? JSONDecoder().decode([WaterEntry].self, from: storedEntries)) ?? []
    }

    private var total: Int { entries.reduce(0) { $0 + $1.milliliters } }

    var body: some View {
        VStack(spacing: 12) {
            Button { showWater = true } label: {
                HStack(spacing: 14) {
                    progressCard(title: "Вода", icon: "drop.fill")
                    Image(systemName: "chevron.right")
                        .expFont(.footnote, weight: .semibold)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Вода")
            .accessibilityValue("\(total.formatted()) мл из \(goal.formatted()) мл")
            .accessibilityIdentifier("water.summary")

            vesselControls { diaryEditor = .entry }
        }
        .expCard(padding: ExpCalcStyle.diaryCardContentInset)
        .sheet(isPresented: $showWater) {
            detail
                .presentationBackground(ExpCalcStyle.canvas)
                .presentationDragIndicator(.hidden)
        }
        .sheet(item: $diaryEditor, content: editorSheet)
    }

    private var detail: some View {
        List {
            VStack(spacing: 12) {
                progressCard(title: "Выпито воды", icon: "drop.fill")
                vesselControls { editor = .entry }
            }
            .listRowSeparator(.hidden)

            if entries.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "drop")
                        .font(.system(size: 38, weight: .light))
                        .foregroundStyle(.blue)
                        .accessibilityHidden(true)
                    Text(Calendar.current.isDateInToday(day) ? "Сегодня ещё нет записей о воде." : "За этот день нет записей о воде.")
                        .expFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else {
                Section {
                    ForEach(entries.reversed().sorted { $0.minutesSinceMidnight > $1.minutesSinceMidnight }) { entry in
                        HStack {
                            Label("\(entry.milliliters.formatted()) мл", systemImage: "drop")
                            Spacer(minLength: 12)
                            Text(entry.timeLabel).foregroundStyle(.secondary)
                        }
                        .expFont(.body)
                        .monospacedDigit()
                        .padding(.vertical, 8)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("water.entry.\(entry.milliliters)")
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Удалить", systemImage: "trash", role: .destructive) { remove(entry) }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(ExpCalcStyle.canvas.ignoresSafeArea())
        .safeAreaInset(edge: .top) {
            HStack {
                ExpIconButton(title: "Назад", icon: "chevron.left") { showWater = false }
                VStack(spacing: 3) {
                    Text("Вода").expFont(.headline).accessibilityAddTraits(.isHeader)
                    Text(day.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "ru_RU"))))
                        .expFont(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                Menu {
                    Button("Цель по воде", systemImage: "target") { editor = .goal }
                    Button("Другой объём", systemImage: "drop") { editor = .entry }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(ExpCalcStyle.green)
                        .frame(width: 44, height: 44)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .accessibilityLabel("Настройки воды")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(ExpCalcStyle.canvas)
        }
        .sheet(item: $editor, content: editorSheet)
    }

    private func vesselControls(onCustom: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: textSize.isAccessibilitySize ? 2 : 5), spacing: 8) {
                ForEach(WaterPreset.allCases) { preset in
                    Button {
                        lastQuickEntry = addEntry(milliliters: preset.rawValue, at: .now)
                        quickSaveFailed = lastQuickEntry == nil
                    } label: {
                        vesselLabel(title: "\(preset.rawValue) мл") {
                            WaterVessel(preset: preset)
                                .stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                                .frame(width: preset.iconSize, height: preset.iconSize)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Добавить \(preset.rawValue) мл")
                    .accessibilityIdentifier("water.quick.\(preset.rawValue)")
                }
                Button(action: onCustom) {
                    vesselLabel(title: "Другой") {
                        Image(systemName: "drop").font(.system(size: 22))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Другой объём воды")
            }

            if quickSaveFailed {
                Text("Не удалось сохранить изменение.").expFont(.footnote).foregroundStyle(.red)
            } else if let entry = lastQuickEntry {
                HStack {
                    Text("Добавлено \(entry.milliliters) мл").expFont(.footnote)
                    Spacer()
                    Button("Отменить") { remove(entry) }
                        .buttonStyle(.borderless)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("water.undo")
                }
            }
        }
    }

    private func vesselLabel<Icon: View>(title: String, @ViewBuilder icon: () -> Icon) -> some View {
        VStack(spacing: 4) {
            icon()
                .frame(height: 31, alignment: .bottom)
                .accessibilityHidden(true)
            Text(title)
                .expFont(.caption2, weight: .semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(.blue)
        .frame(maxWidth: .infinity, minHeight: 54)
        .contentShape(Rectangle())
    }

    private func editorSheet(_ mode: WaterEditor) -> some View {
        WaterInput(mode: mode, goal: goal) { milliliters, time in
            if mode == .goal {
                goal = milliliters
                return true
            }
            return addEntry(milliliters: milliliters, at: time) != nil
        }
        .presentationBackground(ExpCalcStyle.canvas)
        .presentationDetents([.medium, .large])
    }

    private func remove(_ entry: WaterEntry) {
        quickSaveFailed = !saveEntries(entries.filter { $0.id != entry.id })
        if !quickSaveFailed, lastQuickEntry?.id == entry.id { lastQuickEntry = nil }
    }

    private func addEntry(milliliters: Int, at time: Date) -> WaterEntry? {
        let components = Calendar.current.dateComponents([.hour, .minute], from: time)
        guard let hour = components.hour, let minute = components.minute else { return nil }
        let entry = WaterEntry(milliliters: milliliters, hour: hour, minute: minute)
        return saveEntries(entries + [entry]) ? entry : nil
    }

    private func saveEntries(_ updated: [WaterEntry]) -> Bool {
        guard let data = try? JSONEncoder().encode(updated) else { return false }
        storedEntries = data
        return true
    }

    private func progressCard(title: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(title, systemImage: icon)
                .expFont(.subheadline, weight: .semibold)
                .foregroundStyle(.blue)
            Text("\(total.formatted()) мл")
                .expFont(.title3, weight: .semibold)
                .monospacedDigit()
            ProgressView(value: Double(min(total, goal)), total: Double(goal))
                .tint(.blue)
                .accessibilityHidden(true)
            Text("из \(goal.formatted()) мл")
                .expFont(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WaterVessel: Shape {
    let preset: WaterPreset

    func path(in rect: CGRect) -> Path {
        var path = Path()
        switch preset {
        case .small:
            path.move(to: CGPoint(x: 3, y: 10))
            path.addLine(to: CGPoint(x: 18, y: 10))
            path.addQuadCurve(to: CGPoint(x: 11, y: 22), control: CGPoint(x: 18, y: 22))
            path.addQuadCurve(to: CGPoint(x: 3, y: 10), control: CGPoint(x: 3, y: 22))
            path.move(to: CGPoint(x: 18, y: 12))
            path.addCurve(to: CGPoint(x: 17, y: 18), control1: CGPoint(x: 26, y: 10), control2: CGPoint(x: 26, y: 18))
            path.move(to: CGPoint(x: 1, y: 25))
            path.addLine(to: CGPoint(x: 27, y: 25))
        case .glass:
            path.move(to: CGPoint(x: 5, y: 5))
            path.addLine(to: CGPoint(x: 23, y: 5))
            path.addLine(to: CGPoint(x: 20, y: 26))
            path.addLine(to: CGPoint(x: 8, y: 26))
            path.closeSubpath()
            path.move(to: CGPoint(x: 7, y: 15))
            path.addQuadCurve(to: CGPoint(x: 21, y: 15), control: CGPoint(x: 14, y: 18))
        case .mug:
            path.addRoundedRect(in: CGRect(x: 3, y: 5, width: 16, height: 21), cornerSize: CGSize(width: 4, height: 4))
            path.move(to: CGPoint(x: 19, y: 9))
            path.addCurve(to: CGPoint(x: 19, y: 20), control1: CGPoint(x: 29, y: 7), control2: CGPoint(x: 29, y: 22))
            path.move(to: CGPoint(x: 6, y: 12))
            path.addLine(to: CGPoint(x: 16, y: 12))
        case .bottle:
            path.addRoundedRect(in: CGRect(x: 10, y: 2, width: 8, height: 4), cornerSize: CGSize(width: 1, height: 1))
            path.move(to: CGPoint(x: 10, y: 6))
            path.addLine(to: CGPoint(x: 6, y: 11))
            path.addLine(to: CGPoint(x: 6, y: 24))
            path.addQuadCurve(to: CGPoint(x: 8, y: 26), control: CGPoint(x: 6, y: 26))
            path.addLine(to: CGPoint(x: 20, y: 26))
            path.addQuadCurve(to: CGPoint(x: 22, y: 24), control: CGPoint(x: 22, y: 26))
            path.addLine(to: CGPoint(x: 22, y: 11))
            path.addLine(to: CGPoint(x: 18, y: 6))
            for y: CGFloat in [13, 21] {
                path.move(to: CGPoint(x: 6, y: y))
                path.addLine(to: CGPoint(x: 22, y: y))
            }
        }
        return path.applying(CGAffineTransform(scaleX: rect.width / 28, y: rect.height / 28))
    }
}

private enum WaterPreset: Int, CaseIterable, Identifiable {
    case small = 50, glass = 100, mug = 250, bottle = 500

    var id: Int { rawValue }

    var iconSize: CGFloat {
        switch self {
        case .small: 21
        case .glass: 22
        case .mug: 26
        case .bottle: 30
        }
    }
}

private enum WaterEditor: String, Identifiable {
    case entry, goal

    var id: Self { self }
    var title: String { self == .entry ? "Добавить воду" : "Цель по воде" }
}

private struct WaterInput: View {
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
        guard let value = Int(amount.trimmingCharacters(in: .whitespacesAndNewlines)), (1...99_999).contains(value) else {
            return nil
        }
        return value
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(mode.title).expFont(.title2, weight: .semibold).accessibilityAddTraits(.isHeader)
                    Spacer()
                    ExpIconButton(title: "Закрыть", icon: "xmark") { dismiss() }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Объём, мл").expFont(.subheadline).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField("Объём, мл", text: $amount, prompt: Text("0"))
                        .keyboardType(.numberPad)
                        .expInputSurface()
                        .accessibilityIdentifier("water.amount")
                }
                if mode == .entry {
                    DatePicker("Время добавления", selection: $time, displayedComponents: .hourAndMinute)
                        .expFont(.body)
                        .accessibilityIdentifier("water.time")
                }
                if failed {
                    Text("Не удалось сохранить запись.").expFont(.footnote).foregroundStyle(.red)
                }
                Button {
                    guard let milliliters else { return }
                    if onSave(milliliters, time) { dismiss() }
                    else { failed = true }
                } label: {
                    Text("Сохранить").frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glassProminent)
                .disabled(milliliters == nil)
                .accessibilityIdentifier("water.save")
            }
            .padding(18)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}
