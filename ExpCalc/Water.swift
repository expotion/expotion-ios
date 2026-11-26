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
        Button { showWater = true } label: {
            HStack(spacing: 14) {
                progressCard(title: "Вода", icon: "drop.fill")
                Image(systemName: "chevron.right")
                    .expFont(.footnote, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .expCard(padding: ExpCalcStyle.diaryCardContentInset)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Вода")
        .accessibilityValue("\(total.formatted()) мл из \(goal.formatted()) мл")
        .accessibilityIdentifier("water.summary")
        .sheet(isPresented: $showWater) {
            detail
                .presentationBackground(ExpCalcStyle.canvas)
                .presentationDragIndicator(.hidden)
        }
    }

    private var detail: some View {
        ScrollView {
            VStack(spacing: 18) {
                progressCard(title: "Выпито воды", icon: "drop.fill")
                    .expCard(padding: ExpCalcStyle.diaryCardContentInset)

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
                } else {
                    VStack(spacing: 0) {
                        ForEach(entries.sorted { $0.minutesSinceMidnight > $1.minutesSinceMidnight }) { entry in
                            HStack {
                                Label("\(entry.milliliters.formatted()) мл", systemImage: "drop")
                                Spacer(minLength: 12)
                                Text(entry.timeLabel).foregroundStyle(.secondary)
                            }
                            .expFont(.body)
                            .monospacedDigit()
                            .padding(.vertical, 10)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .expCard(padding: ExpCalcStyle.diaryCardContentInset)
                }
            }
            .frame(maxWidth: 680)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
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
                ExpIconButton(title: "Цель по воде", icon: "slider.horizontal.3") { editor = .goal }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(ExpCalcStyle.canvas)
        }
        .safeAreaInset(edge: .bottom) {
            Button { editor = .entry } label: {
                Text("Добавить воду").frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.glassProminent)
            .accessibilityIdentifier("water.add")
            .frame(maxWidth: 680)
            .padding(16)
            .frame(maxWidth: .infinity)
            .background(ExpCalcStyle.canvas)
        }
        .sheet(item: $editor) { mode in
            WaterInput(mode: mode, goal: goal) { milliliters, time in
                if mode == .goal {
                    goal = milliliters
                    return true
                }
                let calendar = Calendar.current
                let entry = WaterEntry(
                    milliliters: milliliters, hour: calendar.component(.hour, from: time),
                    minute: calendar.component(.minute, from: time)
                )
                guard let data = try? JSONEncoder().encode(entries + [entry]) else { return false }
                storedEntries = data
                return true
            }
            .presentationBackground(ExpCalcStyle.canvas)
            .presentationDetents([.medium, .large])
        }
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
