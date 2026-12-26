import Foundation
import Observation

protocol JournalReading: Sendable {
    func cachedDiaryEntries(_ day: String) async -> [Entry]?
    func entries(date: String) async throws -> [Entry]
    func goals(date: String) async throws -> GoalSnapshot
}

protocol JournalWriting: Sendable {
    func duplicate(_ entry: Entry, in meal: MealType) async throws
    func moveEntry(_ entry: Entry, to meal: MealType) async throws -> Entry
    func deleteEntry(id: String, date: String) async throws
}

struct JournalSource: JournalReading {
    let diary: DiaryRepository
    let targets: GoalsRepository

    func entries(date: String) async throws -> [Entry] {
        try await diary.entries(date: date)
    }

    func goals(date: String) async throws -> GoalSnapshot {
        try await targets.goals(date: date)
    }

    func cachedDiaryEntries(_ day: String) async -> [Entry]? {
        await diary.context.diary.cachedEntries(day)
    }
}

extension DiaryRepository: JournalWriting {

    func duplicate(_ entry: Entry, in meal: MealType) async throws {
        _ = try await addEntry(productID: entry.product.id, grams: entry.grams, date: entry.date, meal: meal)
    }
}

struct DiaryDaySummary: Equatable, Sendable {
    let key: String
    let entries: [Entry]
    let goals: Goals

    func crossedCalorieThreshold(from previous: Self) -> Bool {
        guard key == previous.key, goals.cal == previous.goals.cal,
              goals.cal.isFinite, goals.cal > 0 else { return false }
        let threshold = goals.cal * 322 / 100
        return previous.calories < threshold && calories >= threshold
    }

    private var calories: Double {
        entries.reduce(0) { $0 + ($1.product.diaryNutrient(\.caloriesPer100g, grams: $1.grams) ?? 0) }
    }
}

enum DiaryDatePolicy {
    static func adjacent(_ amount: Int, to day: Date, now: Date = .now) -> Date? {
        let calendar = Calendar.current
        guard let next = calendar.date(byAdding: .day, value: amount, to: day),
              calendar.startOfDay(for: next) <= calendar.startOfDay(for: now) else { return nil }
        return next
    }
}

@MainActor
@Observable
final class JournalModel {
    private static let prefetchDelay: Duration = .milliseconds(650)

    private(set) var entries: [Entry] = []
    private(set) var loadedDay: String?
    private(set) var checkedDay: String?
    private(set) var issue: String?
    private(set) var changing: Set<String> = []
    var mealError: String?
    private(set) var summaries: [String: DiaryDaySummary] = [:]
    @ObservationIgnored private var currentLoad: UUID?

    func remember(_ summary: DiaryDaySummary) {
        summaries[summary.key] = summary
    }

    func load(day: String, from source: some JournalReading) async {
        // Pull-to-refresh and day changes may overlap. Only commit the latest load.
        let token = UUID()
        currentLoad = token
        let saved = await source.cachedDiaryEntries(day)
        guard !Task.isCancelled, token == currentLoad else { return }
        if let saved {
            entries = saved
            loadedDay = day
        }
        checkedDay = day
        issue = nil
        do {
            let result = try await source.entries(date: day)
            guard !Task.isCancelled, token == currentLoad else { return }
            loadedDay = day
            entries = result
        } catch {
            guard !Task.isCancelled, token == currentLoad else { return }
            issue = ConnectionRegion.inlineMessage(for: error)
        }
    }

    func prefetch(around date: Date, from source: some JournalReading) async {
        do { try await Task.sleep(for: Self.prefetchDelay) } catch { return }
        let neighbors = [-1, 1].compactMap { DiaryDatePolicy.adjacent($0, to: date).map(DiaryDay.key) }
        let visible = Set(neighbors + [DiaryDay.key(date)])
        summaries = summaries.filter { visible.contains($0.key) }
        await withTaskGroup(of: DiaryDaySummary?.self) { group in
            for neighbor in neighbors {
                group.addTask {
                    do {
                        async let entries = source.entries(date: neighbor)
                        async let goals = source.goals(date: neighbor)
                        return try await DiaryDaySummary(key: neighbor, entries: entries, goals: goals.daily)
                    } catch { return nil }
                }
            }
            for await summary in group {
                guard !Task.isCancelled else { return }
                if let summary { remember(summary) }
            }
        }
    }

    func change(_ entry: Entry, to meal: MealType, duplicate: Bool, using writer: some JournalWriting) async -> Bool {
        guard changing.insert(entry.id).inserted else { return false }
        defer { changing.remove(entry.id) }
        do {
            if duplicate {
                try await writer.duplicate(entry, in: meal)
                RemoteFeatures.shared.reportFoodInput(.manual)
            } else {
                _ = try await writer.moveEntry(entry, to: meal)
            }
            return true
        } catch {
            mealError = ConnectionRegion.inlineMessage(for: error)
            return false
        }
    }

    func scheduleDeletion(_ entry: Entry, undo: RecordDeletionUndo, using writer: some JournalWriting,
                          onCommit: @escaping () -> Void) {
        undo.schedule(.meal(entry.id), title: L("Запись питания удалена")) {
            try await writer.deleteEntry(id: entry.id, date: entry.date)
            onCommit()
        }
    }
}
