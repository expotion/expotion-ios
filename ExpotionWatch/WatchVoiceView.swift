import SwiftUI

struct WatchVoiceView: View {
    let model: WatchVoiceModel

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .multilineTextAlignment(.center)
                .privacySensitive()
        }
        .tint(.watchMint)
        .sensoryFeedback(trigger: model.phase) { old, phase -> SensoryFeedback? in
            if old == .processing && phase == .review { return .selection }
            return phase == .saved ? .success : nil
        }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .idle:
            WatchVoiceHome(day: model.today, refresh: model.refresh, start: model.start)
        case .connecting:
            progress("Связываемся с iPhone")
        case .recording:
            WatchRecording(model: model)
        case .processing:
            progress(model.waitingForPhone ? "Связываемся с iPhone" : "Определяем продукты")
        case .review:
            WatchMealReview(model: model)
        case .saving:
            progress("Сохраняем в дневник")
        case .saved:
            saved
        case .failed:
            failure
        }
    }

    private var title: LocalizedStringKey {
        switch model.phase {
        case .idle: "Сегодня"
        case .review: "Проверка"
        case .saving, .saved: "Дневник"
        default: "Голос"
        }
    }

    private func progress(_ message: LocalizedStringKey) -> some View {
        ScrollView {
            VStack(spacing: 10) {
                ProgressView().accessibilityHidden(true)
                Text(message).font(.headline)
                if model.phase == .processing, !model.transcript.isEmpty {
                    Text(model.transcript)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .truncationMode(.head)
                }
                if model.phase != .saving {
                    Button("Отменить", action: model.cancel)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var saved: some View {
        ScrollView {
            VStack(spacing: 6) {
                Image(systemName: "checkmark.circle")
                    .font(.largeTitle.weight(.medium))
                    .foregroundStyle(Color.watchMint)
                    .accessibilityHidden(true)
                Text("Запись добавлена").font(.headline)
                Text("+\(calorieText(model.addedCalories)) ккал")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button("Готово", action: model.cancel).watchPrimary()
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var failure: some View {
        let issue = model.issue ?? .connection
        return ScrollView {
            VStack(spacing: 8) {
                Image(systemName: issue.symbol)
                    .font(.title2)
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text(issue.explanation)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                if issue != .limit && issue != .checkDiary {
                    Button(action: model.retry) {
                        Text(issue == .unknownSave || issue == .pendingReview ? "Проверить" : "Повторить")
                    }
                    .watchPrimary()
                }
                Button("На главную", action: model.cancel)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

private struct WatchVoiceHome: View {
    let day: WatchDay?
    let refresh: () -> Void
    let start: () -> Void
    @State private var showDetails = false

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 6) {
                Button {
                    if day == nil { refresh() } else { showDetails = true }
                } label: {
                    HStack(spacing: 8) {
                        ring
                            .frame(maxWidth: proxy.size.width * 0.48)
                        VStack(alignment: .leading, spacing: 3) {
                            macro("Б", name: "Белки", value: day?.protein, color: .watchMint)
                            macro("Ж", name: "Жиры", value: day?.fat, color: .orange)
                            macro("У", name: "Углеводы", value: day?.carbs, color: .purple)
                        }
                        .font(.footnote.weight(.medium))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, 9)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("watch.day.totals")
                .accessibilityHint(day == nil ? "Обновить данные с iPhone" : "Показать дневные цели")
                Button(action: start) {
                    Label("Записать", systemImage: "mic.fill")
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .watchPrimary()
                .accessibilityLabel("Записать голосом")
                .accessibilityIdentifier("watch.voice.start")
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .sheet(isPresented: $showDetails) {
            if let day {
                WatchDailyGoals(day: day)
            }
        }
        .onChange(of: day) { _, snapshot in
            if snapshot == nil { showDetails = false }
        }
    }

    private func macro(_ letter: LocalizedStringKey, name: LocalizedStringKey,
                       value: Double?, color: Color) -> some View {
        let amount = value.map(macroText) ?? "—"
        return HStack(spacing: 4) {
            Text(letter)
                .fontWeight(.bold)
                .foregroundStyle(color)
                .frame(minWidth: 15)
            Text("\(amount) г")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(name))
        .accessibilityValue(Text("\(amount) г"))
    }

    private var ring: some View {
        let amount = day.map { calorieText($0.calories) } ?? "—"
        let goal = day.map { calorieText($0.goal) } ?? "—"
        let progress = day.flatMap { $0.goal > 0 ? $0.calories / $0.goal : nil } ?? 0
        return Circle()
            .strokeBorder(Color.watchMint.opacity(0.23), lineWidth: 7)
            .overlay {
                if progress > 0 {
                    Circle()
                        .inset(by: 3.5)
                        .trim(from: 0, to: min(progress, 1))
                        .stroke(Color.watchMint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                VStack(spacing: 0) {
                    Text(amount).font(.title3.bold()).monospacedDigit()
                    Text("ккал").font(.caption2).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(9)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(day == nil ? Text("Нет данных за сегодня") : Text("\(amount) из \(goal) ккал"))
    }
}

private struct WatchDailyGoals: View {
    let day: WatchDay

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    Text("\(calorieText(day.calories)) из \(calorieText(day.goal)) ккал")
                        .font(.headline)
                    detail("Белки", day.protein, day.proteinGoal, .watchMint)
                    detail("Жиры", day.fat, day.fatGoal, .orange)
                    detail("Углеводы", day.carbs, day.carbGoal, .purple)
                }
                .padding(.horizontal, 4)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle("БЖУ")
        }
        .privacySensitive()
    }

    private func detail(_ name: LocalizedStringKey, _ amount: Double, _ goal: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    Text(name).foregroundStyle(color).fixedSize()
                    Spacer(minLength: 0)
                    Text("\(macroText(amount)) / \(macroText(goal)) г").fixedSize()
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).foregroundStyle(color)
                    Text("\(macroText(amount)) / \(macroText(goal)) г")
                }
            }
            .font(.footnote.weight(.medium))
            .monospacedDigit()
            ProgressView(value: goal > 0 ? min(max(amount / goal, 0), 1) : 0)
                .progressViewStyle(.linear)
                .tint(color)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct WatchRecording: View {
    let model: WatchVoiceModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 5) {
            meter
            Group {
                if model.waitingForPhone {
                    Text("Запись идёт. Ждём iPhone…").foregroundStyle(.secondary)
                } else if model.transcript.isEmpty {
                    Text("Говори…").foregroundStyle(.secondary)
                } else {
                    Text(model.transcript)
                }
            }
            .font(.footnote.weight(.medium))
            .lineLimit(3)
            .truncationMode(.head)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 5) {
                Button(action: model.cancel) {
                    Image(systemName: "xmark")
                        .frame(width: 42, height: 42)
                        .background(.white.opacity(0.14), in: Circle())
                }
                .accessibilityLabel("Отменить")
                Button(action: model.stop) {
                    Image(systemName: "stop.fill")
                        .frame(width: 46, height: 46)
                        .background(Color.watchGreen, in: Circle())
                }
                .accessibilityLabel("Завершить запись")
                .accessibilityIdentifier("watch.voice.stop")
                Text(Duration.seconds(model.seconds).formatted(.time(pattern: .minuteSecond)))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(model.seconds >= WatchWire.maxSeconds - 10 ? Color.orange : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .buttonStyle(.plain)
        }
    }

    private var meter: some View {
        let count = 24
        let levels = Array(model.levels.suffix(count))
        return GeometryReader { proxy in
            HStack(spacing: 2) {
                ForEach(0..<count, id: \.self) { i in
                    let index = i + levels.count - count
                    let level = index >= 0 ? levels[index] : 0
                    Capsule()
                        .fill(Color.watchMint)
                        .frame(height: WatchVoiceMeter.barHeight(level: level, available: proxy.size.height))
                }
            }
            .frame(maxHeight: .infinity)
            .animation(reduceMotion ? nil : .linear(duration: 0.1), value: levels)
        }
        .frame(minHeight: 8, maxHeight: 36)
        .padding(.horizontal, 6)
        .accessibilityHidden(true)
    }
}

private struct WatchMealReview: View {
    let model: WatchVoiceModel
    @State private var editing: WatchFood?
    @State private var choosingMeal = false

    private var hasSavedRows: Bool { model.rows.contains(where: \.saved) }
    private var canRemove: Bool { model.rows.filter { !$0.saved }.count > 1 }

    var body: some View {
        ScrollView {
            VStack(spacing: 5) {
                meal
                if model.issue == .save {
                    Text(hasSavedRows ? "Часть уже в дневнике. Повтори для остальных." : "Не удалось сохранить. Попробуй ещё раз.")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                ForEach(model.rows) { row in
                    product(row)
                }
                if model.rows.allSatisfy({ $0.kcalPer100 != nil }) {
                    Button(action: model.save) {
                        Text(hasSavedRows ? "Добавить остальные" : "Добавить")
                    }
                    .watchPrimary()
                    .disabled(!model.canSave)
                    .accessibilityIdentifier("watch.voice.save")
                }
                Button(action: model.cancel) { Text(hasSavedRows ? "Закрыть" : "Отменить") }
                    .tint(Color(white: 0.26))
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .confirmationDialog("Приём пищи", isPresented: $choosingMeal) {
            ForEach(WatchMeal.allCases, id: \.self) { meal in
                Button(meal.title) { model.meal = meal }
            }
        }
        .sheet(item: $editing) { row in
            WatchPortionEditor(row: row, canRemove: canRemove, model: model)
        }
    }

    private var meal: some View {
        Button {
            choosingMeal = true
        } label: {
            HStack(spacing: 4) {
                Text(model.meal.title)
                if !hasSavedRows {
                    Image(systemName: "chevron.down").font(.caption2.bold())
                }
                if model.canSave {
                    let total = model.rows.reduce(0) { $0 + (($1.kcalPer100 ?? 0) * ($1.grams ?? 0) / 100) }
                    Text("· \(calorieText(total)) ккал").foregroundStyle(.white)
                }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.watchMint)
            .frame(maxWidth: .infinity, minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(hasSavedRows)
        .accessibilityIdentifier("watch.voice.meal")
    }

    private func product(_ row: WatchFood) -> some View {
        HStack(spacing: 5) {
            if row.saved {
                productLabel(row)
                Image(systemName: "checkmark").foregroundStyle(Color.watchMint)
            } else {
                Button {
                    editing = row
                } label: {
                    productLabel(row)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .contentShape(Rectangle())
                }
                .accessibilityHint(row.kcalPer100 == nil ? "Найти продукт" : "Изменить порцию")
                .accessibilityIdentifier("watch.voice.portion")
                if row.kcalPer100 == nil && canRemove {
                    Button(role: .destructive) {
                        model.remove(row.id)
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(.red)
                            .frame(width: 38, height: 40)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Убрать \(row.name)")
                }
            }
        }
        .buttonStyle(.plain)
        .frame(minHeight: 40)
        .padding(.horizontal, 10)
        .padding(.vertical, 3)
        .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 16))
    }

    private func productLabel(_ row: WatchFood) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(row.name).font(.footnote.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            Group {
                if row.saved {
                    Text("Уже в дневнике").foregroundStyle(Color.watchMint)
                } else if row.kcalPer100 == nil {
                    Label("Найти", systemImage: "magnifyingglass").foregroundStyle(.orange)
                } else if let grams = row.grams, let kcal = row.kcalPer100 {
                    Text("\(weightText(grams)) г · \(calorieText(kcal * grams / 100)) ккал")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Укажи порцию").foregroundStyle(.orange)
                }
            }
            .font(.caption2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
    }
}

private extension WatchIssue {
    var symbol: String {
        switch self {
        case .phone, .connection, .pendingReview: "iphone.slash"
        case .microphone, .recording, .empty: "mic.slash"
        case .consent, .disabled: "hand.raised"
        case .busy, .expired, .limit: "clock"
        case .tooMany: "list.bullet"
        case .save, .unknownSave, .checkDiary: "exclamationmark.triangle"
        }
    }

    var explanation: LocalizedStringKey {
        switch self {
        case .phone: "Открой Expotion на iPhone и повтори."
        case .consent: "Открой запись голосом в Expotion на iPhone и подтверди обработку данных."
        case .disabled: "Запись голосом недоступна. Проверь функции в Expotion на iPhone."
        case .limit: "Дневной лимит исчерпан. Попробуй завтра."
        case .tooMany: "Слишком много продуктов. Раздели запись на несколько частей."
        case .microphone: "Разреши доступ к микрофону в настройках часов."
        case .recording: "Не удалось записать голос. Попробуй ещё раз."
        case .empty: "Не удалось разобрать еду. Назови продукты и порции."
        case .connection: "Связь прервалась. Проверь подключение iPhone."
        case .expired: "Время записи истекло. Надиктуй ещё раз."
        case .save: "Не удалось сохранить. Попробуй ещё раз."
        case .pendingReview: "Связь прервалась. Проверь, готов ли результат на iPhone."
        case .unknownSave: "Нет ответа от iPhone. Проверь, сохранилась ли запись."
        case .checkDiary: "Проверь дневник на iPhone перед повторной записью."
        case .busy: "iPhone занят. Попробуй чуть позже."
        }
    }
}

private extension WatchMeal {
    var title: LocalizedStringKey {
        switch self {
        case .breakfast: "Завтрак"
        case .lunch: "Обед"
        case .dinner: "Ужин"
        case .snack: "Перекус"
        }
    }
}

func calorieText(_ value: Double) -> String {
    guard value.isFinite else { return "—" }
    if abs(value) >= 10_000_000 {
        return value.formatted(.number.notation(.scientific).precision(.significantDigits(3)))
    }
    return value.formatted(.number.precision(.fractionLength(0)))
}

private func macroText(_ value: Double) -> String {
    if abs(value) >= 10_000 { return calorieText(value) }
    return value.formatted(.number.precision(.fractionLength(0...1)))
}

func weightText(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0...2)))
}

extension Color {
    static let watchMint = Color(red: 0.20, green: 0.89, blue: 0.47)
    static let watchGreen = Color(red: 0.086, green: 0.638, blue: 0.29)
}

extension View {
    func watchPrimary() -> some View {
        buttonStyle(.borderedProminent)
            .tint(.watchGreen)
            .foregroundStyle(.white)
            .font(.body.weight(.medium))
    }
}
