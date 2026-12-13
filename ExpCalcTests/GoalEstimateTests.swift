import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct GoalEstimateTests {
    @Test func maintenanceAndPace() {
        let model = GoalsEditorModel(goals: .standard, onboarding: true)
        model.params = GoalEstimate(height: "183", age: "29", weight: "107")
        #expect(model.params.maintenance == 2489)
        model.selectMode(.lose)
        model.calculate(rate: 1)
        #expect(model.calories == "1389")
        #expect(model.pace?.band == 2)
        #expect(model.pace?.days(to: 95) == 84)
        #expect(model.savedRate == -1)
        #expect(model.difference == 0)
        model.target = "95,00"
        #expect(model.canSave)
        model.selectMode(.gain)
        #expect(!model.canSave)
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
            for (field, value) in zip(fields, inputs) where field != omitted {
                model.edit(field, value)
            }
            #expect(model.derived == omitted)
            #expect(fields.map { model[$0] } == inputs)
            #expect(model.canSave)
        }
        let manual = GoalsEditorModel(goals: .standard, onboarding: true)
        manual.edit(.protein, "30")
        manual.edit(.fat, "100")
        manual.edit(.carbs, "100")
        manual.edit(.protein, "40")
        #expect(manual.calories == "1460")
        manual.edit(.calories, "950")
        #expect(!manual.canSave)
        manual.balance()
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
            #expect(!m.canSave)
        }
    }
}
