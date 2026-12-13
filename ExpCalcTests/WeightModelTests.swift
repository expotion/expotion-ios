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

    @Test func saveBalancesManualCalories() async throws {
        for amount in [950, 2400] {
            let model = GoalsEditorModel(goals: Goals(cal: 2000, prot: 150, fat: 60, carb: 215))
            model.params.weight = "85"
            model.edit(.calories, String(amount))
            #expect(model.canSave && model.willBalance)
            let saved = try #require(await model.save(to: WeightFixture()))
            #expect(saved.cal == Double(amount))
            let energy = saved.prot * 4 + saved.fat * 9 + saved.carb * 4
            #expect(abs(energy - saved.cal) < 0.001)
            if amount == 2400 {
                #expect(saved.prot == 127.5 && abs(saved.fat - 76.5) < 0.03)
            }
        }
        let model = GoalsEditorModel(goals: .standard, onboarding: true)
        model.manualEntry()
        model.params.weight = "85"
        model.edit(.calories, "1950")
        #expect(model.canSave)
        let saved = await model.save(to: WeightFixture())
        #expect(saved?.cal == 1950 && model.difference == 0)
        model.edit(.calories, "1300")
        model.edit(.protein, "300")
        #expect(model.canSave && model.willBalance)
        model.settleEdits()
        #expect(model.difference == 0)
        model.edit(.calories, "0")
        #expect(model.canSave && model.calories == "1")
    }

    @Test func oneCalorieAndCustomMacrosAreAllowedWithoutMeasurements() async throws {
        let model = GoalsEditorModel(goals: .standard, onboarding: true)
        model.manualEntry()
        model.edit(.calories, "0")
        #expect(model.calories == "1" && model.canSave)
        let saved = try #require(await model.save(to: WeightFixture()))
        #expect(saved.cal == 1)
        model.params.weight = "107"
        model.edit(.calories, "2000")
        model.edit(.protein, "0")
        model.edit(.fat, "0")
        model.edit(.carbs, "500")
        model.settleEdits()
        let custom = try #require(await model.save(to: WeightFixture()))
        #expect(custom.prot == 0 && custom.fat == 0 && custom.carb == 500)
        #expect(model.proteinMessage != nil)
    }

    @Test func manualEntryPreservesHiddenWeightPlan() async throws {
        let goals = Goals(cal: 2200, prot: 130, fat: 80, carb: 240, mode: .lose, targetWeightKg: 77, weeklyChangeKg: -0.4)
        let model = GoalsEditorModel(goals: goals)
        model.edit(.calories, "2100")
        let saved = try #require(await model.save(to: WeightFixture()))
        #expect(saved.targetWeightKg == 77 && saved.weeklyChangeKg == -0.4)
        #expect(saved.goalMode == .lose && saved.cal == 2100)
    }

    @Test func manualModeOnlyKeepsMacrosAndDropsOppositePlan() async throws {
        let goals = Goals(cal: 2200, prot: 130, fat: 80, carb: 240, mode: .lose, targetWeightKg: 77, weeklyChangeKg: -0.4)
        let model = GoalsEditorModel(goals: goals)
        model.selectMode(.gain)
        let saved = try #require(await model.save(to: WeightFixture()))
        #expect(saved.goalMode == .gain && saved.cal == 2200)
        #expect(saved.prot == 130 && saved.fat == 80 && saved.carb == 240)
        #expect(saved.weeklyChangeKg == nil && saved.targetWeightKg == nil)
    }

    @Test func legacyTargetsFitBeforeAnyEdits() {
        let model = GoalsEditorModel(goals: Goals(cal: 2000, prot: 150, fat: 67, carb: 250))
        #expect(model.calories == "2000" && model.difference == 0)
        #expect(model.protein == "150" && model.fat == "67")
        #expect(DiaryDay.number(model.carbs) == 199.25)
        #expect(model.warning == nil && !model.willBalance)
    }

    @Test func excessiveMacroFitsOnDebounceOrImmediateSave() async throws {
        for field in [GoalsEditorModel.Field.protein, .fat, .carbs] {
            for waitForDebounce in [true, false] {
                let model = GoalsEditorModel(goals: .standard, onboarding: true)
                model.manualEntry()
                model.edit(.calories, "2000")
                model.edit(field, "1200")
                #expect(model.willBalance && model.warning == nil)
                if waitForDebounce {
                    model.settleEdits()
                    #expect(model.difference == 0 && !model.willBalance)
                }
                let saved = try #require(await model.save(to: WeightFixture()))
                #expect(saved.cal == 2000)
                #expect(abs(saved.prot * 4 + saved.fat * 9 + saved.carb * 4 - saved.cal) < 0.001)
            }
        }
    }

    @Test func caloriesFollowMacrosUntilExplicitlyEntered() async throws {
        let model = GoalsEditorModel(goals: .standard, onboarding: true)
        model.manualEntry()
        model.edit(.protein, "100")
        model.edit(.fat, "60,1")
        model.edit(.carbs, "200")
        model.settleEdits()
        #expect(model.calories == "1741" && model.derived == .calories)
        model.edit(.carbs, "230")
        #expect(model.calories == "1861")
        let saved = try #require(await model.save(to: WeightFixture()))
        #expect(saved.cal == 1861 && model.difference == 0)
    }

    @Test func goalsValidateBeforeWriting() async {
        let model = GoalsEditorModel(goals: .standard)
        let data = WeightFixture()
        model.params.weight = "85"
        model.edit(.calories, "2130")
        model.edit(.protein, "141,5")
        model.mode = .gain
        let saved = await model.save(to: data)
        #expect(saved?.cal == 2130)
        #expect(saved?.prot == 141.5)
        #expect(saved?.goalMode == .gain)
        #expect(model.difference == 0)
        model.edit(.fat, "1,2,3")
        #expect(await model.save(to: data) == nil)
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
