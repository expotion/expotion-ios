import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct TrackerNavigationTests {
    @Test func newestShortcutWaitsForDismissalAndResetsSearchOptions() {
        let navigation = TrackerCoordinator()
        navigation.sheet = .product
        navigation.open(.init(shortcut: .more), expert: true)
        navigation.open(.init(shortcut: .barcode), expert: true)
        #expect(navigation.sheet == nil)
        #expect(navigation.search == nil)
        navigation.resumeAfterDismissal(expert: true)
        #expect(navigation.search?.entryPoint == .barcode)
        #expect(navigation.isEntryScannerVisible)
        navigation.closeSearch()
        #expect(!navigation.isEntryScannerVisible)
        navigation.open(.init(shortcut: .breakfast), expert: false)
        #expect(navigation.search?.meal == .breakfast)
        #expect(navigation.search?.entryPoint == .keyboard)
        navigation.resumeAfterDismissal(expert: false)
        #expect(navigation.search?.meal == .breakfast)
    }

    @Test func routineShortcutRequiresExpertMode() {
        let navigation = TrackerCoordinator()
        let request = NutritionShortcutRouter.Request(shortcut: .addRoutine)
        navigation.open(request, expert: false)
        #expect(navigation.activeTab == .profile)
        #expect(navigation.profilePath == [.proSettings])
        #expect(!navigation.showsComposer)
        navigation.open(request, expert: true)
        #expect(navigation.activeTab == .routine)
        #expect(navigation.createRoutineOnEntry)
        #expect(navigation.routineShortcutID == request.id)
    }

    @Test func midnightFollowsTodayButPreservesHistoricalSelection() throws {
        let before = try #require(DiaryDay.date("2026-12-31"))
        let now = try #require(DiaryDay.date("2027-01-01"))
        let model = TrackerDayModel(now: before)
        model.refreshDate(now: now)
        #expect(model.day == now)
        #expect(DiaryDatePolicy.adjacent(1, to: now, now: now) == nil)
        model.day = before
        model.refreshDate(now: try #require(DiaryDay.date("2027-01-02")))
        #expect(model.day == before)
    }

    @Test func historicalGoalDoesNotChangeWhenSavingToday() async throws {
        let before = try #require(DiaryDay.date("2026-12-11"))
        let now = try #require(DiaryDay.date("2026-12-12"))
        let model = TrackerDayModel(now: now)
        model.day = before
        await model.loadGoals(from: FixedGoals())
        var updated = Goals.standard
        updated.cal += 100
        model.apply(updated, now: now)
        #expect(model.dailyGoals == .standard)
        #expect(model.currentGoals == updated)
        model.day = now
        #expect(model.dailyGoals == nil)
        model.apply(updated, now: now)
        #expect(model.dailyGoals == updated)
    }

    @Test func swipeDistinguishesDeletingScrollingAndMovingBetweenDays() {
        func offset(_ x: CGFloat, _ y: CGFloat = 0, predicted: CGFloat = 0, inRow: Bool = false) -> Int? {
            DiarySwipePolicy.dayOffset(
                translation: CGSize(width: x, height: y), predictedX: predicted, startsInMeal: inRow
            )
        }
        #expect(offset(-100, inRow: true) == nil)
        #expect(offset(-100) == 1)
        #expect(offset(55, inRow: true) == -1)
        #expect(offset(54) == nil)
        #expect(offset(80, 90) == nil)
        #expect(offset(-24, predicted: -101) == 1)
        #expect(offset(-24, predicted: 101) == nil)
    }

    private struct FixedGoals: DiaryGoalsReading {
        func cachedDiaryGoals(_ day: String) async -> GoalSnapshot? { nil }
        func goals(date: String) async throws -> GoalSnapshot {
            GoalSnapshot(daily: .standard, current: .standard)
        }
    }
}
