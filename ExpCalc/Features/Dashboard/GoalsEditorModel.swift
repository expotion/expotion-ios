import Foundation
import Observation

protocol DashboardGoalsWriting: Sendable {
    func saveGoals(_ goals: Goals) async throws -> Goals
}

extension GoalsRepository: DashboardGoalsWriting {}

@MainActor @Observable
final class GoalsEditorModel {
    var calories: String
    var protein: String
    var fat: String
    var carbs: String
    var mode: NutritionGoalMode
    private(set) var saving = false
    var issue: String?

    init(goals: Goals) {
        calories = goals.cal.formatted(.number.grouping(.never).precision(.fractionLength(0)))
        protein = String(goals.prot)
        fat = String(goals.fat)
        carbs = String(goals.carb)
        mode = goals.goalMode
    }

    private var draft: Goals? {
        guard let cal = Int(calories), cal > 0,
              let prot = DiaryDay.number(protein), prot >= 0,
              let fat = DiaryDay.number(fat), fat >= 0,
              let carb = DiaryDay.number(carbs), carb >= 0 else { return nil }
        return Goals(cal: Double(cal), prot: prot, fat: fat, carb: carb, mode: mode)
    }

    var canSave: Bool { !saving && draft != nil }

    func save(to writer: any DashboardGoalsWriting) async -> Goals? {
        guard let draft, !saving else { return nil }
        saving = true
        issue = nil
        defer { saving = false }
        do { return try await writer.saveGoals(draft) }
        catch {
            issue = ConnectionRegion.inlineMessage(for: error)
            return nil
        }
    }
}
