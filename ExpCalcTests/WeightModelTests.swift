import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct WeightModelTests {
    private let day = "2026-03-12"

    @Test func timelinePreservesMeasurementsAndUndoFiltering() async {
        let data = WeightFixture(rows: [
            Weight(id: "late", kg: 73, date: day, time: "15:30"),
            Weight(id: "early", kg: 74, date: day, time: "06:00"),
            Weight(id: "invalid", kg: .nan, date: day),
            Weight(id: "previous", kg: 77, date: "2026-03-11"),
            Weight(id: "summary", kg: 75, date: day)
        ])
        let model = DashboardModel()
        await model.load(weights: data, diary: data)
        #expect(model.loaded)
        #expect(await data.requestedTimed == true)
        let regular = model.history(expert: false) { _ in false }
        #expect(regular.visible.map(\.id) == ["previous", "summary"])
        #expect(regular.days[day]?.map(\.id) == ["summary", "early", "late"])
        #expect(regular.latestByDate[day] == 73)
        #expect(regular.recentDays == [day, "2026-03-11"])
        #expect(regular.change == -2)
        #expect(model.history(expert: false, excluding: { $0 == "summary" }).visible.last?.kg == 73)
        model.apply(Weight(id: "updated", kg: 72, date: day, time: "15:30"))
        let expert = model.history(expert: true) { _ in false }
        #expect(expert.visible.map(\.kg) == [77, 75, 74, 72])
        #expect(expert.change == -5)
        #expect(WeightHistory.average(in: expert.days[day] ?? []) == 221.0 / 3)
    }

    @Test func updatingTimedMeasurementPreservesItsOriginalTimeAndDate() async throws {
        let original = Weight(id: "existing", kg: 84, date: day, time: "07:03")
        let writer = WeightFixture()
        let editor = WeightEditorModel(day: .now, editing: original)
        editor.update("83,4")
        let saved = await editor.save(to: writer, expert: false)
        #expect(saved?.kg == 83.4)
        #expect(saved?.date == day)
        #expect(saved?.time == "07:03")
        #expect(!editor.saving)
        #expect(editor.issue == nil)
    }

    @Test func editorPreservesDraftsAndRejectsInvalidAmounts() async throws {
        let date = try #require(DiaryDay.date(day))
        let data = WeightFixture(rows: [Weight(id: "daily", kg: 80, date: day)])
        let model = WeightEditorModel(day: date, now: date)
        await model.load(from: data, expert: false)
        #expect(await data.requestedTimed == false)
        #expect(model.record(expert: false)?.kg == 80)
        #expect(model.record(expert: true) == nil)
        model.update("78,5")
        model.date = try #require(DiaryDay.date("2026-03-11"))
        for invalid in ["NaN", "inf", "0", "-2", ""] {
            model.update(invalid)
            #expect(!model.canSave(expert: true))
            let result = await model.save(to: data, expert: true)
            #expect(result == nil)
        }
        #expect(await data.writes == 0)
        model.date = date
        #expect(model.kilograms(expert: true) == "78,5")
        let saved = await model.save(to: data, expert: true)
        #expect(saved?.time == "12:00")
        #expect(saved?.kg == 78.5)
        #expect(await data.writes == 1)
    }

    @Test func goalsValidateBeforeWriting() async {
        let model = GoalsEditorModel(goals: .standard)
        let data = WeightFixture()
        model.calories = "0"
        #expect(!model.canSave)
        model.calories = "2130"
        model.protein = "141,5"
        // With the legacy 250 g of carbs this would exceed the new 2,130 kcal budget.
        #expect(!model.canSave)
        model.carbs = "240"
        model.mode = .gain
        let saved = await model.save(to: data)
        #expect(saved?.cal == 2130)
        #expect(saved?.prot == 141.5)
        #expect(saved?.goalMode == .gain)
    }
}

private actor WeightFixture: WeightReading, WeightWriting, DashboardEntryReading, DashboardGoalsWriting {
    let rows: [Weight]
    private(set) var requestedTimed: Bool?
    private(set) var writes = 0

    init(rows: [Weight] = []) {
        self.rows = rows
    }

    func weights(timed: Bool) async throws -> [Weight] {
        requestedTimed = timed
        return rows
    }

    func entries(date: String) async throws -> [Entry] { [] }
    func saveGoals(_ goals: Goals) async throws -> Goals { goals }

    func saveWeight(kg: Double, date: String, time: String?) async throws -> Weight {
        writes += 1
        return Weight(id: "saved", kg: kg, date: date, time: time)
    }
}
