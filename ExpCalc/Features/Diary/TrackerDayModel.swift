import Foundation
import Observation

protocol DiaryGoalsReading: Sendable {
    func cachedDiaryGoals(_ day: String) async -> GoalSnapshot?
    func goals(date: String) async throws -> GoalSnapshot
}

extension GoalsRepository: DiaryGoalsReading {
    func cachedDiaryGoals(_ day: String) async -> GoalSnapshot? {
        await context.diary.cachedGoals(day)
    }
}

/// The selected day's historical goals can differ from the current ones in the editor.
@MainActor
@Observable
final class TrackerDayModel {
    var day: Date
    private var todayKey: String
    private var goalDay: String?
    private var snapshot: GoalSnapshot?
    private(set) var needsGoalSetup = false
    private(set) var goalsError: String?
    private(set) var goalsRevision = 0
    private(set) var revision = 0
    private(set) var surfaceRevision = 0

    init(now: Date = .now) {
        day = now
        todayKey = DiaryDay.key(now)
    }

    var selectedDay: String { DiaryDay.key(day) }
    var dailyGoals: Goals? { goalDay == selectedDay ? snapshot?.daily : nil }
    var currentGoals: Goals? { snapshot?.current }

    func refreshDate(now: Date = .now) {
        let dateKey = DiaryDay.key(now)
        guard todayKey != dateKey else { return }
        if selectedDay == todayKey { day = now }
        todayKey = dateKey
    }

    func refreshSurfaces() { surfaceRevision += 1 }
    func recordsChanged() { revision += 1 }

    func syncFinished() {
        recordsChanged()
        goalsRevision += 1
    }

    func apply(_ goals: Goals, now: Date = .now) {
        needsGoalSetup = false
        if selectedDay == DiaryDay.key(now) {
            goalDay = selectedDay
            snapshot = GoalSnapshot(daily: goals, current: goals)
        } else if let snapshot {
            self.snapshot = GoalSnapshot(daily: snapshot.daily, current: goals)
        }
        goalsRevision += 1
    }

    func loadGoals(from source: some DiaryGoalsReading) async {
        needsGoalSetup = false
        let requestedDay = selectedDay
        let requestedRevision = goalsRevision
        func stillCurrent() -> Bool {
            !Task.isCancelled && selectedDay == requestedDay && goalsRevision == requestedRevision
        }
        if goalDay != requestedDay, let saved = await source.cachedDiaryGoals(requestedDay) {
            guard stillCurrent() else { return }
            goalDay = requestedDay
            snapshot = saved
        }
        goalsError = nil
        do {
            let result = try await source.goals(date: requestedDay)
            guard stillCurrent() else { return }
            goalDay = requestedDay
            snapshot = result
            needsGoalSetup = result.current.hasCustomGoals == false
        } catch {
            guard stillCurrent() else { return }
            goalsError = ConnectionRegion.inlineMessage(for: error)
        }
    }
}
