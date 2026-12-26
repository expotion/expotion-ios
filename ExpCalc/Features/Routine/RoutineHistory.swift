import Foundation
import Observation

@MainActor @Observable
final class RoutineHistory {
    private let source: any RoutineReading
    private static let years = 2
    // Each API request includes both the start day and the end day.
    private static let pageDays = 93
    private var days: [String: RoutineDay] = [:]
    private var activeLoad: UUID?
    @ObservationIgnored private var edits: [String: [String: Bool]] = [:]
    private(set) var errorMessage: String?
    private(set) var revision = 0

    init(source: any RoutineReading) {
        self.source = source
    }

    var loading: Bool { activeLoad != nil }

    func retry() { revision += 1 }

    func record(_ completion: RoutineCompletion) {
        let date = completion.date
        if let index = days[date]?.items.firstIndex(where: { $0.id == completion.id }) {
            days[date]?.items[index].completed = completion.completed
        }
        // Reapply changes made while earlier pages were already in flight.
        if loading { edits[date, default: [:]][completion.id] = completion.completed }
    }

    func points(
        overlay: [String: RoutineDay], through today: Date, calendar: Calendar,
        checked: (RoutineItem, String) -> Bool
    ) -> [RoutineChartPoint] {
        let dates = Set(days.keys).union(overlay.keys).sorted()
        let cutoff = DiaryDay.key(today)
        return dates.compactMap { key in
            guard key <= cutoff, let date = DiaryDay.date(key) else { return nil }
            let items = (overlay[key] ?? days[key])?.items ?? []
            return RoutineChartPoint(
                date: calendar.startOfDay(for: date), completed: items.filter { checked($0, key) }.count, planned: items.count
            )
        }
    }

    func load(through today: Date, calendar: Calendar) async {
        let token = UUID()
        activeLoad = token
        errorMessage = nil
        let start = calendar.date(byAdding: .year, value: -Self.years, to: today) ?? today
        var end = today
        var fetched: [String: RoutineDay] = [:]
        defer { if activeLoad == token { activeLoad = nil } }
        do {
            while end >= start {
                let from = max(start, calendar.date(byAdding: .day, value: 1 - Self.pageDays, to: end) ?? end)
                let result = try await source.routineDays(from: DiaryDay.key(from), to: DiaryDay.key(end))
                try Task.checkCancellation()
                guard activeLoad == token else { return }
                for day in result { fetched[day.date] = day }
                guard let next = calendar.date(byAdding: .day, value: -1, to: from), next < end else { break }
                end = next
            }
            for (date, changes) in edits {
                guard var day = fetched[date] else { continue }
                for index in day.items.indices {
                    if let completed = changes[day.items[index].id] {
                        day.items[index].completed = completed
                    }
                }
                fetched[date] = day
            }
            edits.removeAll()
            days = fetched
        } catch {
            guard !Task.isCancelled, activeLoad == token, !ConnectionRegion.needsCheck(error) else { return }
            errorMessage = L("Не удалось загрузить всю историю")
        }
    }
}
