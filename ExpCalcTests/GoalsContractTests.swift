import Foundation
import Testing
@testable import ExpCalc

struct GoalsContractTests {
    private let plan = Goals(cal: 2100, prot: 140, fat: 70, carb: 230, mode: .lose,
                             targetWeightKg: 73.5, weeklyChangeKg: -0.25, hasCustomGoals: true)

    @Test func legacyResponsesKeepUnknownStatus() throws {
        let json = #"{"goals":{"cal":2000,"prot":150,"fat":67,"carb":250}}"#
        let result = try JSONDecoder().decode(GoalsEnvelope.self, from: Data(json.utf8)).snapshot
        #expect(result.current == .standard)
        #expect(result.current.hasCustomGoals == nil)
    }

    @Test(arguments: [false, true])
    func serverStatusAppliesOnlyToCurrentGoals(_ status: Bool) throws {
        let json = """
        {"goals":{"cal":2000,"prot":150,"fat":67,"carb":250},
         "currentGoals":{"cal":2100,"prot":140,"fat":70,"carb":230,"mode":"lose",
                         "targetWeightKg":73.5,"weeklyChangeKg":-0.25},
         "hasCustomGoals":\(status)}
        """
        let result = try JSONDecoder().decode(GoalsEnvelope.self, from: Data(json.utf8)).snapshot
        #expect(result.daily == .standard)
        #expect(result.current.hasCustomGoals == status)
        #expect(result.current.hasSameTargets(as: plan))
        #expect(result.cached.current.hasCustomGoals == (status ? true : nil))
        #expect(result.cached.current.hasSameTargets(as: plan))
    }

    @Test func putIncludesSignedPlanAndExplicitNullsForClearing() throws {
        func body(_ goals: Goals) throws -> [String: Any] {
            let data = try JSONEncoder().encode(GoalUpdate(goals: goals, timeZone: "UTC"))
            return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let update = try body(plan)
        #expect(update["targetWeightKg"] as? Double == 73.5)
        #expect(update["weeklyChangeKg"] as? Double == -0.25)
        #expect(update["mode"] as? String == "lose")
        #expect(update["timeZone"] as? String == "UTC")
        #expect(update["hasCustomGoals"] == nil)
        let cleared = try body(.standard)
        #expect(cleared["targetWeightKg"] is NSNull)
        #expect(cleared["weeklyChangeKg"] is NSNull)
        #expect(cleared["mode"] == nil)
    }

    @Test func targetComparisonDetectsPartialSaves() {
        var changed = plan
        changed.targetWeightKg = nil
        #expect(!changed.hasSameTargets(as: plan))
        changed = plan
        changed.weeklyChangeKg = 0.25
        #expect(!changed.hasSameTargets(as: plan))
    }

    @Test func pendingGoalSurvivesRestartAndOverridesStaleRemote() throws {
        let day = "2026-12-13"
        var draft = plan
        draft.hasCustomGoals = nil
        var state = MetricSnapshot()
        state.pending.append(PendingMetric(change: .goals(draft, day)))
        state.overlay()
        let data = try JSONEncoder().encode(state)
        var restored = try JSONDecoder().decode(MetricSnapshot.self, from: data)
        #expect(restored.current == plan)
        restored.current = .standard
        restored.overlay()
        #expect(restored.current == plan)
        #expect(restored.daily[day] == plan)
    }
}
