import Foundation
import Testing
@testable import ExpCalc

private actor RoutineFixture: RoutineManaging {
    enum Failure: Error { case declined }

    private let marksFail: Bool
    private(set) var requests: [RoutineWindow] = []
    private(set) var marks: [RoutineCompletion] = []
    private(set) var archived: [String] = []
    private(set) var renamed: [String] = []

    init(marksFail: Bool = false) { self.marksFail = marksFail }

    func routineDays(from: String, to: String) async throws -> [RoutineDay] {
        requests.append(RoutineWindow(from: from, to: to))
        let items = ["a", "b"].map { RoutineItem(id: $0, title: $0, completed: false) }
        return ["2026-12-12", "2026-12-13"].filter { $0 >= from && $0 <= to }.map {
            RoutineDay(date: $0, items: items)
        }
    }

    func createRoutine(title: String, date: String, recurrence: RoutineRecurrence, weekdays: [Int]?) async throws -> String {
        title
    }

    func renameRoutine(id: String, title: String) async throws { renamed.append(id) }

    func archiveRoutine(id: String, date: String) async throws { archived.append(id) }

    func markRoutine(id: String, date: String, completed: Bool) async throws {
        if marksFail { throw Failure.declined }
        marks.append(RoutineCompletion(id: id, date: date, completed: completed))
    }
}

@MainActor
struct RoutineModelTests {
    private let today = DiaryDay.date("2026-12-12")!

    @Test func weekSelectionAndFutureMarks() async throws {
        let model = RoutineModel(repository: RoutineFixture(), now: { today })
        #expect(model.window == RoutineWindow(from: "2026-12-07", to: "2026-12-13"))
        await model.load(model.window)
        let item = try #require(model.selectedItems.first)
        #expect(model.canCheck(item))
        model.selectedDay = try #require(DiaryDay.date("2026-12-13"))
        #expect(!model.canCheck(item))
        #expect(model.chartPoints.count == 1)
        model.moveWeek(1)
        #expect(!model.loaded)
        #expect(!model.canEdit)
    }

    @Test func concurrentMarksRefreshOnceAndCanBeUndone() async throws {
        let fixture = RoutineFixture()
        let model = RoutineModel(repository: fixture, now: { today })
        await model.load(model.window)
        let a = try #require(model.selectedItems.first)
        let b = try #require(model.selectedItems.last)
        var notifications = 0
        let first = model.toggle(a) { notifications += 1 }
        let second = model.toggle(b) { notifications += 1 }
        let duplicate = model.toggle(a) { notifications += 1 }
        #expect(duplicate == nil)
        #expect(!model.canNavigate)
        #expect(model.chartPoints.first?.completed == 2)
        await first?.value
        await second?.value
        #expect(notifications == 1)
        #expect(model.canNavigate)
        #expect(model.chartPoints.first?.completed == 2)
        let updated = try #require(model.selectedItems.first)
        await model.toggle(updated) { notifications += 1 }?.value
        #expect(model.chartPoints.first?.completed == 1)
        #expect(notifications == 2)
        #expect(await fixture.marks.map(\.completed) == [true, true, false])
    }

    @Test func rejectionRollsBackOptimisticCheck() async throws {
        let model = RoutineModel(repository: RoutineFixture(marksFail: true), now: { today })
        await model.load(model.window)
        let item = try #require(model.selectedItems.first)
        let pending = model.toggle(item) { Issue.record("Unexpected refresh after failure") }
        #expect(model.checked(item, on: model.selectedKey))
        await pending?.value
        #expect(!model.checked(item, on: model.selectedKey))
        #expect(model.mutationError != nil)
        #expect(model.canEdit)
    }

    @Test func weekdaysDetermineImmediateVisibilityAndMutationsInvalidateHistory() async throws {
        let fixture = RoutineFixture()
        let model = RoutineModel(repository: fixture, now: { today })
        await model.load(model.window)
        try await model.save(item: nil, date: today, title: "fri", recurrence: .daily, weekdays: [5])
        try await model.save(item: nil, date: today, title: "sat", recurrence: .daily, weekdays: [6])
        #expect(model.selectedItems.map(\.title) == ["a", "b", "sat"])
        let item = try #require(model.selectedItems.last)
        try await model.save(item: item, date: today, title: "new", recurrence: .daily, weekdays: nil)
        #expect(await fixture.renamed == ["sat"])
        #expect(model.history.revision == 2)
        var notifications = 0
        await model.archive(item) { notifications += 1 }?.value
        #expect(await fixture.archived == ["sat"])
        #expect(notifications == 1)
        #expect(model.history.revision == 3)
        #expect(model.revision == 4)
    }

    @Test func historyPagesCoverTwoYearsWithoutGapsOrOverlaps() async throws {
        let fixture = RoutineFixture()
        let model = RoutineModel(repository: fixture, now: { today })
        await model.loadHistory()
        let ranges = await fixture.requests
        #expect(ranges.first?.to == "2026-12-12")
        #expect(ranges.last?.from == "2024-12-12")
        for (newer, older) in zip(ranges, ranges.dropFirst()) {
            let from = try #require(DiaryDay.date(newer.from))
            let to = try #require(DiaryDay.date(older.to))
            #expect(model.calendar.dateComponents([.day], from: to, to: from).day == 1)
        }
        #expect(model.chartPoints.count == 1)
        #expect(model.chartPoints.first?.planned == 2)
    }
}
