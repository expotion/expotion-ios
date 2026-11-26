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
                        vesselLabel(preset.symbol, title: "+\(preset.rawValue) мл")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Добавить \(preset.rawValue) мл")
                    .accessibilityIdentifier("water.quick.\(preset.rawValue)")
                }
                Button(action: onCustom) {
                    vesselLabel("drop", title: "Другой", addsPlus: true)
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

    private func vesselLabel(_ symbol: String, title: String, addsPlus: Bool = false) -> some View {
        VStack(spacing: 4) {
            Group {
                if symbol == "glass" {
                    WaterGlass().stroke(.blue, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                        .frame(width: 17, height: 22)
                } else {
                    Image(systemName: symbol)
                        .font(.title2)
                        .overlay {
                            if addsPlus { Image(systemName: "plus").font(.system(size: 8, weight: .bold)).offset(y: 3) }
                        }
                }
            }
            .frame(height: 26)
            .accessibilityHidden(true)
            Text(title)
                .expFont(.caption2, weight: .semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(.blue)
        .frame(maxWidth: .infinity, minHeight: 54)
        .background(Color.blue.opacity(0.08), in: .rect(cornerRadius: 12))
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

private struct WaterGlass: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.width * 0.78, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.width * 0.22, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

private enum WaterPreset: Int, CaseIterable, Identifiable {
    case small = 50, glass = 100, mug = 250, bottle = 500

    var id: Int { rawValue }

    var symbol: String {
        switch self {
        case .small: "cup.and.saucer"
        case .glass: "glass"
        case .mug: "mug"
        case .bottle: "waterbottle"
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
