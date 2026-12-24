import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct GoalEstimateTests {
    @Test func growingEnergyAndAgeBounds() {
        let model = GoalsEditorModel(goals: .standard)
        model.params = GoalEstimate(height: "150", age: "15", weight: "45", activity: .light)
        model.selectMode(.lose)
        model.calculate(rate: 1)
        #expect(model.calories == "2300" && model.difference == 0)
        #expect(model.mode == .lose && model.pace != nil && model.savedRate == -1)
        model.moveSlider(to: GoalEstimate.Pace(kg: 45, weekly: -0.1, gain: false).sliderValue)
        #expect(model.savedRate == -0.1 && model.calories == "2300")
        model.selectMode(.gain)
        model.moveSlider(to: GoalEstimate.Pace(kg: 45, weekly: 0.1, gain: true).sliderValue)
        #expect(model.savedRate == 0.1 && model.calories == "2300")
        model.selectMode(.maintain)
        #expect(model.pace?.sliderValue == 0.5 && model.savedRate == 0)
        model.params = GoalEstimate(female: true, height: "130", age: "10", weight: "27")
        #expect(model.params.maintenance == 1420)
        model.params.age = "9"
        #expect(model.params.maintenance == nil && model.params.inputHint != nil)
        model.params = GoalEstimate(height: "170", age: "18", weight: "60", known: "2000")
        #expect(model.params.maintenance == 2000 && model.params.growing)
        model.params.age = "19"
        #expect(!model.params.growing)
    }

    @Test func maintenanceAndPace() {
        let model = GoalsEditorModel(goals: .standard, onboarding: true)
        model.params = GoalEstimate(height: "183", age: "29", weight: "107")
        #expect(model.params.maintenance == 2489)
        model.selectMode(.lose)
        model.calculate(rate: 1)
        #expect(model.calories == "1389")
        #expect(model.pace?.band == 2)
        #expect(model.savedRate == -1)
        #expect(model.difference == 0)
        model.target = "95,00"
        #expect(model.canSave)
        model.selectMode(.gain)
        #expect(model.canSave)
        model.target = ""
        #expect(model.canSave)
        model.calculate(rate: 0.4)
        #expect(model.pace?.band == 2)
        #expect(model.savedRate == 0.4)
        model.params = GoalEstimate(female: true, height: "155", age: "29", weight: "48", activity: .light)
        #expect(model.params.maintenance == 1571)
        model.params.known = "1650"
        #expect(model.params.maintenance == 1650)
    }

    @Test func eachMissingFieldIsDerivedAndExplicitLimitWins() {
        let fields = GoalsEditorModel.Field.allCases
        let inputs = ["1420", "30", "100", "100"]
        for omitted in fields {
            let model = GoalsEditorModel(goals: .standard, onboarding: true)
            model.params.weight = "50"
            for (field, value) in zip(fields, inputs) where field != omitted {
                model.edit(field, value)
            }
            #expect(model.derived == omitted)
            #expect(fields.map { model[$0] } == inputs)
            #expect(model.canSave)
        }
        let manual = GoalsEditorModel(goals: .standard, onboarding: true)
        manual.params.weight = "50"
        manual.edit(.protein, "30")
        manual.edit(.fat, "100")
        manual.edit(.carbs, "100")
        manual.edit(.protein, "40")
        #expect(manual.calories == "1460")
        manual.edit(.calories, "950")
        #expect(manual.canSave && manual.willBalance)
        #expect(manual.calories == "950")
        #expect(manual.canSave && manual.warning != nil)
    }

    @Test func percentagesAtExtremeWeights() {
        for (kg, speed) in [(40.0, 1.0), (300.0, 5.0)] {
            let m = GoalsEditorModel(goals: .standard)
            m.params = GoalEstimate(height: "183", age: "29", weight: String(kg))
            m.selectMode(.lose)
            m.calculate(rate: speed)
            #expect(m.pace?.band == 4)
            #expect(m.estimateUnavailable)
            #expect(m.canSave && m.warning != nil && (Int(m.calories) ?? 0) >= 1)
        }
    }

    @Test func weightBasedAllocationAndEnergyShares() {
        let model = GoalsEditorModel(goals: .standard)
        model.params.weight = "80"
        model.balance()
        #expect(model.protein == "120")
        #expect(model.fat == "72")
        #expect(model.carbs == "218")
        #expect(model.fraction(.protein) == 0.24)
        #expect(model.fraction(.fat) == 0.324)
        #expect(model.difference == 0)
        model.edit(.calories, "1100")
        model.settleEdits()
        #expect(model.protein == "120" && model.difference == 0)
        model.edit(.calories, "1")
        model.settleEdits()
        #expect(model.canSave && model.difference == 0)
    }

    @Test func calculatorBackRestoresManualFields() {
        let model = GoalsEditorModel(goals: .standard, onboarding: true)
        model.manualEntry()
        model.params = GoalEstimate(height: "183", age: "29", weight: "107")
        model.edit(.calories, "2100")
        model.openParameters()
        model.calculate()
        model.selectMode(.gain)
        model.openParameters()
        model.leaveParameters()
        #expect(model.step == .editor && !model.calculated)
        #expect(model.calories == "2100" && model.mode == .lose && model.pace?.weekly == -0.35)
    }

    @Test func explicitMacrosOverrideProteinAdvice() {
        let model = GoalsEditorModel(goals: .standard)
        model.params.weight = "107.01"
        model.edit(.fat, "0")
        model.edit(.protein, "0")
        model.edit(.carbs, "500")
        model.settleEdits()
        #expect(model.fat == "0")
        #expect(model.protein == "0" && model.proteinMessage != nil)
        #expect(model.minimumProtein == 6421)
        #expect(model.difference == 0 && model.canSave)
        model.edit(.protein, "80")
        model.settleEdits()
        #expect(model.protein == "80" && model.fat == "0")
        #expect(model.difference == 0)
    }

    @Test func restoredSliderAndCarbsFollowRate() {
        let goals = Goals(cal: 1950, prot: 140, fat: 60, carb: 200, mode: .lose, weeklyChangeKg: -0.5)
        let model = GoalsEditorModel(goals: goals)
        model.params = GoalEstimate(height: "180", age: "29", weight: "80", known: "2500")
        model.restorePace()
        #expect(model.pace?.weekly == -0.5 && model.calories == "1950")
        #expect(model.protein == "140" && model.fat == "60")
        model.target = "70"
        model.openParameters()
        model.params.age = ""
        model.leaveParameters()
        #expect(model.params.age == "29" && model.target == "70")
        #expect(model.pace?.weekly == -0.5)
        model.moveSlider(to: GoalEstimate.Pace(kg: 80, weekly: -1, gain: false).sliderValue)
        #expect(model.calories == "1400" && model.difference == 0)
        #expect(model.protein == "120" && model.fat == "72" && model.carbs == "68")
        model.selectMode(.gain)
        model.moveSlider(to: GoalEstimate.Pace(kg: 80, weekly: 0.25, gain: true).sliderValue)
        #expect(model.calories == "2775" && model.savedRate == 0.25)
        model.selectMode(.maintain)
        #expect(model.pace?.sliderValue == 0.5)
    }

    @Test func restoredManualCaloriesDriveSliderWithoutRecalculation() {
        let model = GoalsEditorModel(goals: Goals(cal: 1822, prot: 72, fat: 46, carb: 280))
        model.params = GoalEstimate(age: "29", weight: "48", known: "1800")
        model.restorePace()
        #expect(model.pace?.weekly == 0.02 && model.mode == .gain)
        #expect(model.calories == "1822" && model.protein == "72" && model.fat == "46" && model.carbs == "280")
        model.edit(.calories, "1470")
        #expect(model.mode == .lose && model.pace?.weekly == -0.3)
        model.moveSlider(to: 0.5)
        #expect(model.mode == .maintain && model.calories == "1800")
    }

    @Test func paceRequiresWeightAndAgeButAllowsUnknownMaintenance() {
        let model = GoalsEditorModel(goals: .standard)
        model.params = GoalEstimate(weight: "80")
        #expect(model.pace == nil)
        model.params.age = "100"
        #expect(model.pace == nil)
        model.params.age = "29"
        model.params.weight = "301"
        #expect(model.pace == nil)
        model.params.weight = "80"
        model.restorePace()
        #expect(model.pace != nil && model.maintenance == nil)
        model.moveSlider(to: 0.375)
        #expect(model.mode == .lose && model.calories == "2000")
        model.params.age = "15"
        model.params.height = "150"
        model.moveSlider(to: 0.625)
        #expect(model.mode == .gain && model.calories == "2000")
    }

    @Test func typedEnergyBeyondScaleKeepsRate() {
        let model = GoalsEditorModel(goals: .standard)
        model.params = GoalEstimate(height: "180", age: "29", weight: "75", known: "2669")
        model.selectMode(.lose)
        model.calculate()
        model.edit(.calories, "1")
        model.settleEdits()
        #expect(model.savedRate == -2.43 && model.calories == "1")
        #expect(model.pace?.sliderValue == 0 && model.pace?.band == 4)
        #expect(model.difference == 0 && model.warning != nil)
        model.edit(.calories, "2119")
        #expect(model.savedRate == -0.5 && (model.pace?.sliderValue ?? 1) < 0.5)
        model.edit(.calories, "2669")
        #expect(model.pace?.sliderValue == 0.5)
        model.selectMode(.gain)
        model.edit(.calories, "3769")
        #expect(model.savedRate == 1 && model.pace?.sliderValue == 1)
    }

    @Test func bidirectionalScaleTracksAllInputs() {
        let model = GoalsEditorModel(goals: .standard)
        model.params = GoalEstimate(height: "183", age: "29", weight: "107")
        model.calculate()
        model.selectMode(.lose)
        #expect(model.calories == "2192")
        model.moveSlider(to: 0.5)
        #expect(model.mode == .maintain && model.calories == "2489")
        model.moveSlider(to: 0.625)
        #expect(model.mode == .gain && model.pace?.band == 1)
        model.edit(.calories, "1224")
        #expect(model.mode == .lose && model.savedRate == -1.15 && model.pace?.band == 3)
        model.edit(.calories, "2489")
        #expect(model.mode == .maintain && model.pace?.sliderValue == 0.5)
        model.edit(.calories, "2599")
        #expect(model.mode == .gain && model.savedRate == 0.1)
        for kg in [30.0, 75, 107, 300] {
            var last = -100.0
            for i in 0...200 {
                let rate = GoalEstimate.Pace.rate(at: Double(i)/200, kg: kg)
                #expect(rate >= last)
                last = rate
                let pos = GoalEstimate.Pace(kg: kg, weekly: rate, gain: rate > 0).sliderValue
                #expect(GoalEstimate.Pace.rate(at: pos, kg: kg) == rate)
            }
        }
    }

    @Test func roundingNeverExceedsBudget() {
        for kg in [30, 71, 107, 300] {
            for calories in [73, 180, 799, 1000, 1999, 2350, 99999] {
                for keeping in [nil, .calories, .protein, .fat, .carbs] as [GoalsEditorModel.Field?] {
                    let result = GoalsEditorModel.MacroAllocation(budget: calories * 100, minimum: kg * 60,
                        p: 0, f: 15631, c: 50000, keeping: keeping, weight: Double(kg))
                    guard let result else {
                        #expect(calories * 100 < kg * 240)
                        continue
                    }
                    #expect(result.protein >= kg * 60 && result.fat >= 0 && result.carbs >= 0)
                    #expect(4 * result.protein + 9 * result.fat + 4 * result.carbs == calories * 100)
                }
            }
        }
    }
}
