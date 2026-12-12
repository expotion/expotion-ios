import Foundation
import Observation

struct RoutineWindow: Hashable {
    let from: String
    let to: String
}

@MainActor @Observable
final class RoutineModel {
    private let repository: any RoutineManaging
    private let now: () -> Date
    let history: RoutineHistory

    var selectedDay: Date
    private(set) var days: [String: RoutineDay] = [:]
    private var loadedWindow: RoutineWindow?
    private var activeLoad: UUID?
    private(set) var revision = 0
    private(set) var loadError: String?
    var mutationError: String?
    private(set) var working = false
    private var pendingCompletions: [String: RoutineCompletion] = [:]
    @ObservationIgnored private var savedCompletion = false

    init(repository: any RoutineManaging, now: @escaping () -> Date = { .now }) {
        self.repository = repository
        self.now = now
        history = RoutineHistory(source: repository)
        selectedDay = now()
    }

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        calendar.firstWeekday = 2
        return calendar
    }

    var week: [Date] {
        let start = calendar.dateInterval(of: .weekOfYear, for: selectedDay)?.start ?? selectedDay
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    var today: Date { calendar.startOfDay(for: now()) }

    var window: RoutineWindow {
        let dates = week
        return RoutineWindow(from: DiaryDay.key(dates.first ?? selectedDay), to: DiaryDay.key(dates.last ?? selectedDay))
    }

    var selectedKey: String { DiaryDay.key(selectedDay) }
    var selectedItems: [RoutineItem] { days[selectedKey]?.items ?? [] }
    var loaded: Bool { loadedWindow == window }
    var canNavigate: Bool { !working && pendingCompletions.isEmpty }
    private var canInteract: Bool { !working && activeLoad == nil && loaded && loadError == nil }
    var canEdit: Bool { canInteract && pendingCompletions.isEmpty }

    func canCheck(_ item: RoutineItem) -> Bool {
        canInteract && selectedKey <= DiaryDay.key(today) && pendingCompletions[item.id] == nil
    }

    func checked(_ item: RoutineItem, on key: String) -> Bool {
        if let change = pendingCompletions[item.id], change.date == key { return change.completed }
        return item.completed
    }

    var chartPoints: [RoutineChartPoint] {
        history.points(overlay: days, through: today, calendar: calendar, checked: checked)
    }

    func moveWeek(_ step: Int) {
        if let day = calendar.date(byAdding: .weekOfYear, value: step, to: selectedDay) { selectedDay = day }
    }

    func retry() { revision += 1 }

    func invalidate() {
        retry()
        history.retry()
    }

    func loadHistory() async {
        await history.load(through: today, calendar: calendar)
    }

    func load(_ request: RoutineWindow) async {
        guard !working else { return }
        let token = UUID()
        activeLoad = token
        loadError = nil
        defer { if activeLoad == token { activeLoad = nil } }
        do {
            let result = try await repository.routineDays(from: request.from, to: request.to)
            try Task.checkCancellation()
            guard activeLoad == token, request == window else { return }
            days = result.reduce(into: [:]) { $0[$1.date] = $1 }
            loadedWindow = request
        } catch {
            guard !Task.isCancelled, activeLoad == token, request == window else { return }
            loadError = ConnectionRegion.inlineMessage(for: error)
        }
    }

    func save(item: RoutineItem?, date: Date, title: String, recurrence: RoutineRecurrence, weekdays: [Int]?) async throws {
        if let item {
            try await repository.renameRoutine(id: item.id, title: title)
            retry()
            return
        }
        let key = DiaryDay.key(date)
        let id = try await repository.createRoutine(title: title, date: key, recurrence: recurrence, weekdays: weekdays)
        // Calendar weekdays start at Sunday = 1. The server uses ISO Monday = 1.
        let weekday = (calendar.component(.weekday, from: date) + 5) % 7 + 1
        if recurrence == .once || weekdays?.contains(weekday) != false,
           days[key]?.items.contains(where: { $0.id == id }) == false {
            days[key]?.items.append(RoutineItem(id: id, title: title, completed: false))
        }
        invalidate()
    }

    // One notification refreshes the diary and widgets when the last concurrent mark settles.
    @discardableResult
    func toggle(_ item: RoutineItem, onMutation: @escaping () -> Void) -> Task<Void, Never>? {
        guard canCheck(item) else { return nil }
        let change = RoutineCompletion(id: item.id, date: selectedKey, completed: !item.completed)
        pendingCompletions[item.id] = change
        return Task {
            defer {
                pendingCompletions[item.id] = nil
                if savedCompletion && pendingCompletions.isEmpty {
                    savedCompletion = false
                    onMutation()
                }
            }
            do {
                try await repository.markRoutine(id: change.id, date: change.date, completed: change.completed)
                if let index = days[change.date]?.items.firstIndex(where: { $0.id == item.id }) {
                    days[change.date]?.items[index].completed = change.completed
                }
                history.record(change)
                savedCompletion = true
            } catch {
                mutationError = ConnectionRegion.inlineMessage(for: error)
            }
        }
    }

    @discardableResult
    func archive(_ item: RoutineItem, onMutation: @escaping () -> Void) -> Task<Void, Never>? {
        guard canEdit else { return nil }
        let date = selectedKey
        working = true
        return Task {
            defer { working = false }
            do {
                try await repository.archiveRoutine(id: item.id, date: date)
                invalidate()
                onMutation()
            } catch {
                mutationError = ConnectionRegion.inlineMessage(for: error)
            }
        }
    }
}
