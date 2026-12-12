import SwiftUI

struct RoutineView<Header: View>: View {
    let api: APIClient
    @Binding var createOnEntry: Bool
    var onMutation: () -> Void = {}
    @ViewBuilder let header: () -> Header

    @State private var selectedDay = Date.now
    @State private var period: RoutinePeriod = .week
    @State private var days: [String: RoutineDay] = [:]
    @State private var chartHistory: [String: RoutineDay] = [:]
    @State private var historyError: String?
    @State private var historyLoad: UUID?
    @State private var historyEdits: [String: [String: Bool]] = [:]
    @State private var historyRetry = 0
    @State private var loadedWindow: RoutineWindow?
    @State private var revision = 0
    @State private var activeLoad: UUID?
    private var loading: Bool { activeLoad != nil }
    @State private var loadError: String?
    @State private var mutationError: String?
    @State private var editor: RoutineEditorRoute?
    @State private var archiveItem: RoutineItem?
    @State private var working = false
    @State private var pendingCompletions: [String: RoutineCompletion] = [:]
    @State private var savedCompletion = false
    @Environment(\.scenePhase) private var scenePhase

    private let locale = Locale(identifier: "ru_RU")
    private let weekdays = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        calendar.firstWeekday = 2
        return calendar
    }

    private var week: [Date] {
        let start = calendar.dateInterval(of: .weekOfYear, for: selectedDay)?.start ?? selectedDay
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    private var today: Date { calendar.startOfDay(for: .now) }

    private var historyStart: Date {
        calendar.date(byAdding: .year, value: -2, to: today) ?? today
    }

    private var window: RoutineWindow {
        RoutineWindow(from: DiaryDay.key(week.first ?? selectedDay), to: DiaryDay.key(week.last ?? selectedDay))
    }

    private var selectedKey: String { DiaryDay.key(selectedDay) }
    private var selectedItems: [RoutineItem] { days[selectedKey]?.items ?? [] }
    private var canInteract: Bool { !working && !loading && loadedWindow == window && loadError == nil }
    private var canEdit: Bool { canInteract && pendingCompletions.isEmpty }
    private var canCheck: Bool { canInteract && selectedKey <= DiaryDay.key(.now) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                header()
                heading
                weekPicker

                if let loadError {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Не удалось загрузить рутину").expFont(.headline)
                        Text(loadError).expFont(.footnote).foregroundStyle(.secondary)
                        Button("Повторить") { revision += 1 }
                            .buttonStyle(.glass).tint(.primary)
                    }
                    .expCard()
                } else if loadedWindow != window {
                    ProgressView().frame(maxWidth: .infinity).expCard()
                } else {
                    checklist
                    if loadedWindow == window { progressChart }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(ExpCalcStyle.canvas.ignoresSafeArea())
        .refreshable {
            await load(window)
            await loadChartHistory()
        }
        .onReceive(NotificationCenter.default.publisher(for: .offlineSyncFinished)) { _ in
            revision += 1
            historyRetry += 1
        }
        .task(id: historyRetry) { await loadChartHistory() }
        .task(id: RoutineRequest(window: window, revision: revision, active: scenePhase == .active)) {
            if scenePhase == .active { await load(window) }
        }
        .onChange(of: createOnEntry, initial: true) { _, requested in
            guard requested else { return }
            createOnEntry = false
            selectedDay = today
            editor = RoutineEditorRoute(date: today, item: nil)
        }
        .sheet(item: $editor) { route in
            RoutineEditor(route: route, date: route.date) { title, repeatMode, repeatDays in
                if let item = route.item {
                    try await api.renameRoutine(id: item.id, title: title)
                } else {
                    let date = DiaryDay.key(route.date)
                    let id = try await api.createRoutine(title: title, date: date, recurrence: repeatMode, weekdays: repeatDays)
                    let isoWeekday = (calendar.component(.weekday, from: route.date) + 5) % 7 + 1
                    if repeatMode == .once || repeatDays?.contains(isoWeekday) != false,
                       days[date] != nil {
                        days[date]?.items.append(RoutineItem(id: id, title: title, completed: false))
                    }
                    historyRetry += 1
                }
                revision += 1
                onMutation()
            }
        }
        .confirmationDialog(
            "Убрать цель из рутины?",
            isPresented: Binding(get: { archiveItem != nil }, set: { if !$0 { archiveItem = nil } }),
            titleVisibility: .visible,
            presenting: archiveItem
        ) { item in
            Button("Убрать", role: .destructive) { archive(item) }
        } message: { _ in
            Text("Цель исчезнет с выбранного дня. Предыдущие отметки сохранятся.")
        }
        .alert("Не удалось сохранить", isPresented: Binding(
            get: { mutationError != nil }, set: { if !$0 { mutationError = nil } }
        )) {
            Button("ОК", role: .cancel) { mutationError = nil }
        } message: {
            Text(mutationError ?? "")
        }
    }

    private var heading: some View {
        HStack {
            Text("Рутина").expFont(.largeTitle, weight: .semibold)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            ExpIconButton(title: "Добавить цель", icon: "plus") {
                editor = RoutineEditorRoute(date: selectedDay, item: nil)
            }
            .disabled(!canEdit)
            .accessibilityIdentifier("routine.add")
        }
    }

    private var weekPicker: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                ExpIconButton(title: "Предыдущая неделя", icon: "chevron.left", size: 36) { moveWeek(-1) }
                Spacer(minLength: 0)
                Button { selectedDay = .now } label: {
                    Text(weekTitle)
                        .expFont(.subheadline, weight: .semibold)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Вернуться к сегодняшнему дню")
                Spacer(minLength: 0)
                ExpIconButton(title: "Следующая неделя", icon: "chevron.right", size: 36) { moveWeek(1) }
            }
            HStack(spacing: 2) {
                ForEach(Array(week.enumerated()), id: \.element) { index, date in
                    dayButton(date, title: weekdays[index])
                }
            }
        }
        .disabled(working || !pendingCompletions.isEmpty)
        .expCard(padding: 10, horizontalPadding: 10, radius: ExpCalcStyle.mediumCardRadius)
    }

    private var weekTitle: String {
        guard let first = week.first, let last = week.last else { return "" }
        let format = DateIntervalFormatter()
        format.locale = locale
        format.timeZone = calendar.timeZone
        format.dateTemplate = "d MMM"
        return format.string(from: first, to: last)
    }

    private func dayButton(_ date: Date, title: String) -> some View {
        let key = DiaryDay.key(date)
        let isSelected = key == selectedKey
        let items = days[key]?.items ?? []
        let count = items.filter { checked($0, on: key) }.count
        return Button { selectedDay = date } label: {
            VStack(spacing: 3) {
                Text(title).expFont(.caption2, weight: .medium)
                Text(date.formatted(.dateTime.day())).expFont(.subheadline, weight: .semibold)
                Circle()
                    .fill(items.isEmpty ? Color.clear : count == items.count ? ExpCalcStyle.green : Color.secondary.opacity(0.4))
                    .frame(width: 4, height: 4)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(isSelected ? ExpCalcStyle.green : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(isSelected ? ExpCalcStyle.green.opacity(0.10) : .clear, in: .rect(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).day().month().locale(locale)))
        .accessibilityValue(items.isEmpty ? "Нет целей" : "Выполнено \(count) из \(items.count)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("routine.day.\(key)")
    }

    private var checklist: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(calendar.isDateInToday(selectedDay) ? "Сегодня" : selectedDay.formatted(.dateTime.day().month(.wide).locale(locale)))
                    .expFont(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if !calendar.isDateInToday(selectedDay) {
                    Button("Сегодня") { selectedDay = .now }
                        .buttonStyle(.glass)
                        .tint(.primary)
                        .controlSize(.small)
                        .disabled(working)
                }
                if !selectedItems.isEmpty {
                    let completed = selectedItems.filter { checked($0, on: selectedKey) }.count
                    Text("\(completed) из \(selectedItems.count)")
                        .expFont(.caption, weight: .semibold).monospacedDigit()
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Выполнено \(completed) из \(selectedItems.count)")
                }
            }

            if selectedItems.isEmpty {
                Text("На этот день пока нет целей")
                    .expFont(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(selectedItems) { item in
                    if item.id != selectedItems.first?.id { Divider() }
                    Button { toggle(item) } label: {
                        HStack(spacing: 12) {
                            let isChecked = checked(item, on: selectedKey)
                            ExpSymbol(isChecked ? "checkmark.circle.fill" : "circle", size: 20, weight: .medium)
                                .foregroundStyle(isChecked ? ExpCalcStyle.green : Color.secondary)
                                .accessibilityHidden(true)
                            Text(item.title)
                                .expFont(.body)
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canCheck || pendingCompletions[item.id] != nil)
                    .accessibilityValue(checked(item, on: selectedKey) ? "Выполнено" : "Не выполнено")
                    .accessibilityIdentifier("routine.item.\(item.id)")
                    .contextMenu {
                        Button("Переименовать", systemImage: "pencil") { editor = RoutineEditorRoute(date: selectedDay, item: item) }
                            .disabled(!canEdit)
                        Button("Убрать из рутины", systemImage: "archivebox", role: .destructive) { archiveItem = item }
                            .disabled(!canEdit)
                    }
                }
            }
        }
        .expCard(padding: 14, radius: ExpCalcStyle.mediumCardRadius)
    }

    private var progressChart: some View {
        let dates = (Set(chartHistory.keys).union(days.keys)).sorted()
        let cutoff = DiaryDay.key(today)
        let points = dates.compactMap { key -> RoutineChartPoint? in
            guard key <= cutoff, let date = DiaryDay.date(key) else { return nil }
            let items = (days[key] ?? chartHistory[key])?.items ?? []
            return RoutineChartPoint(
                date: calendar.startOfDay(for: date), completed: items.filter { checked($0, on: key) }.count, planned: items.count
            )
        }
        return VStack(alignment: .leading, spacing: 8) {
            RoutineChart(points: points, period: period, anchor: min(calendar.startOfDay(for: selectedDay), today)) {
                Picker("Период", selection: $period) {
                    ForEach(RoutinePeriod.allCases) { value in
                        Text(value.title).accessibilityLabel(value.accessibleTitle).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("routine.period")
            }
            .id(period)
            if historyLoad != nil {
                ProgressView("Загружаем историю")
                    .expFont(.caption)
            } else if let historyError {
                HStack {
                    Text(historyError).expFont(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Повторить") { historyRetry += 1 }.expFont(.caption, weight: .semibold)
                }
            }
        }
    }

    private func loadChartHistory() async {
        let token = UUID()
        historyLoad = token
        historyError = nil
        let start = historyStart
        var end = today
        var fetched: [String: RoutineDay] = [:]
        defer { if historyLoad == token { historyLoad = nil } }
        do {
            while end >= start {
                let from = max(start, calendar.date(byAdding: .day, value: -92, to: end) ?? end)
                let result = try await api.routineDays(from: DiaryDay.key(from), to: DiaryDay.key(end))
                try Task.checkCancellation()
                guard historyLoad == token else { return }
                for day in result { fetched[day.date] = day }
                guard let next = calendar.date(byAdding: .day, value: -1, to: from), next < end else { break }
                end = next
            }
            for (date, edits) in historyEdits {
                guard var day = fetched[date] else { continue }
                for index in day.items.indices {
                    if let completed = edits[day.items[index].id] {
                        day.items[index].completed = completed
                    }
                }
                fetched[date] = day
            }
            historyEdits.removeAll()
            chartHistory = fetched
        } catch {
            guard !Task.isCancelled, historyLoad == token, !ConnectionRegion.needsCheck(error) else { return }
            historyError = "Не удалось загрузить всю историю"
        }
    }

    private func moveWeek(_ step: Int) {
        if let day = calendar.date(byAdding: .weekOfYear, value: step, to: selectedDay) { selectedDay = day }
    }

    private func checked(_ item: RoutineItem, on key: String) -> Bool {
        if let pendingCompletion = pendingCompletions[item.id], pendingCompletion.date == key {
            return pendingCompletion.completed
        }
        return item.completed
    }

    private func load(_ request: RoutineWindow) async {
        guard !working else { return }
        let token = UUID()
        activeLoad = token
        loadError = nil
        defer { if activeLoad == token { activeLoad = nil } }
        do {
            let result = try await api.routineDays(from: request.from, to: request.to)
            try Task.checkCancellation()
            guard activeLoad == token, request == window else { return }
            days = result.reduce(into: [:]) { $0[$1.date] = $1 }
            loadedWindow = request
        } catch {
            guard !Task.isCancelled, activeLoad == token, request == window else { return }
            loadError = ConnectionRegion.inlineMessage(for: error)
        }
    }

    private func toggle(_ item: RoutineItem) {
        guard canCheck, pendingCompletions[item.id] == nil else { return }
        let date = selectedKey
        let completed = !item.completed
        pendingCompletions[item.id] = RoutineCompletion(id: item.id, date: date, completed: completed)
        Task {
            defer {
                pendingCompletions[item.id] = nil
                if savedCompletion && pendingCompletions.isEmpty {
                    savedCompletion = false
                    onMutation()
                }
            }
            do {
                try await api.setRoutineCompletion(id: item.id, date: date, completed: completed)
                if let index = days[date]?.items.firstIndex(where: { $0.id == item.id }) {
                    days[date]?.items[index].completed = completed
                }
                if let index = chartHistory[date]?.items.firstIndex(where: { $0.id == item.id }) {
                    chartHistory[date]?.items[index].completed = completed
                }
                if historyLoad != nil { historyEdits[date, default: [:]][item.id] = completed }
                savedCompletion = true
            } catch {
                mutationError = ConnectionRegion.inlineMessage(for: error)
            }
        }
    }

    private func archive(_ item: RoutineItem) {
        guard canEdit else { return }
        let date = selectedKey
        working = true
        Task {
            do {
                try await api.archiveRoutine(id: item.id, date: date)
                working = false
                revision += 1
                historyRetry += 1
                onMutation()
            } catch {
                working = false
                mutationError = ConnectionRegion.inlineMessage(for: error)
            }
        }
    }
}

private struct RoutineWindow: Hashable {
    let from: String
    let to: String
}

private struct RoutineRequest: Hashable {
    let window: RoutineWindow
    let revision: Int
    let active: Bool
}

private struct RoutineEditorRoute: Identifiable {
    let id = UUID()
    let date: Date
    let item: RoutineItem?
}

private struct RoutineEditor: View {
    let route: RoutineEditorRoute
    let date: Date
    let save: (String, RoutineRecurrence, [Int]?) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var oneTime = false
    @State private var weekdays = Set(1...7)
    @State private var saving = false
    @State private var issue: String?
    @FocusState private var focused: Bool

    private let weekdayNames = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
    private let titleLimit = 200
    private var recurrence: RoutineRecurrence { oneTime ? .once : .daily }
    private var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isValid: Bool { !cleanTitle.isEmpty && cleanTitle.utf16.count <= titleLimit && (recurrence == .once || !weekdays.isEmpty) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(route.item == nil ? "Новая цель" : "Переименовать цель")
                        .expFont(.title2, weight: .semibold).accessibilityAddTraits(.isHeader)
                    TextField("Название цели", text: $title)
                        .textInputAutocapitalization(.sentences)
                        .focused($focused)
                        .expInputSurface()
                        .accessibilityIdentifier("routine.title")
                        .submitLabel(.return)
                        .onSubmit(submit)

                    if route.item == nil {
                        Text(oneTime ? "На выбранную дату" : "Повторять по дням")
                            .expFont(.subheadline, weight: .semibold)
                        Toggle("Разовая цель", isOn: $oneTime)
                            .tint(ExpCalcStyle.green)
                            .expInputSurface()
                            .accessibilityIdentifier("routine.oneTime")
                        if !oneTime { weekdayPicker }
                        Text(date.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "ru_RU"))))
                            .expFont(.footnote).foregroundStyle(.secondary)
                            .accessibilityLabel("Дата начала")
                    }

                    if let issue { Text(issue).expFont(.footnote).foregroundStyle(.red) }
                    if cleanTitle.utf16.count > titleLimit {
                        Text("До \(titleLimit) символов").expFont(.footnote).foregroundStyle(.secondary)
                    }
                    ExpPrimaryButton(title: saving ? "Сохраняем…" : "Сохранить", action: submit)
                        .disabled(!isValid || saving)
                        .accessibilityIdentifier("routine.save")
                }
                .padding(20)
            }
            .background(ExpCalcStyle.canvas.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть", systemImage: "xmark") { dismiss() }
                        .tint(.primary).disabled(saving)
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .task { title = route.item?.title ?? ""; focused = true }
    }

    private var weekdayPicker: some View {
        HStack(spacing: 4) {
            ForEach(1...7, id: \.self) { weekday in
                let selected = weekdays.contains(weekday)
                Button {
                    if selected { weekdays.remove(weekday) } else { weekdays.insert(weekday) }
                } label: {
                    Text(weekdayNames[weekday - 1])
                        .expFont(.caption, weight: .semibold)
                        .foregroundStyle(selected ? ExpCalcStyle.green : Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(selected ? ExpCalcStyle.green.opacity(0.13) : ExpCalcStyle.surface, in: .rect(cornerRadius: 9))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func submit() {
        guard isValid, !saving else { return }
        saving = true
        focused = false
        issue = nil
        Task {
            defer { saving = false }
            do {
                try await save(cleanTitle, recurrence, recurrence == .daily && weekdays.count < 7 ? weekdays.sorted() : nil)
                dismiss()
            } catch {
                issue = ConnectionRegion.inlineMessage(for: error)
            }
        }
    }
}
