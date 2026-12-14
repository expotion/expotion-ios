import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct TrackerNavigationTests {
    @Test func newestShortcutWaitsForDismissalAndResetsSearchOptions() {
        let navigation = TrackerCoordinator()
        navigation.sheet = .product
        navigation.open(.init(shortcut: .more), features: .init(expert: true))
        navigation.open(.init(shortcut: .barcode), features: .init(expert: true))
        #expect(navigation.sheet == nil)
        #expect(navigation.search == nil)
        navigation.resumeAfterDismissal(features: .init(expert: true))
        #expect(navigation.search?.entryPoint == .barcode)
        #expect(navigation.isEntryScannerVisible)
        navigation.closeSearch()
        #expect(!navigation.isEntryScannerVisible)
        navigation.open(.init(shortcut: .breakfast), features: .init())
        #expect(navigation.search?.meal == .breakfast)
        #expect(navigation.search?.entryPoint == .keyboard)
        navigation.resumeAfterDismissal(features: .init())
        #expect(navigation.search?.meal == .breakfast)
    }

    @Test func routineIsIndependentOfExpertLayout() {
        let navigation = TrackerCoordinator()
        let request = NutritionShortcutRouter.Request(shortcut: .addRoutine)
        let expert = FeatureAccess(expert: true, routine: false)
        navigation.open(request, features: expert)
        #expect(navigation.activeTab == .diary)
        #expect(!navigation.createRoutineOnEntry)

        let standard = FeatureAccess(routine: true)
        navigation.open(request, features: standard)
        #expect(navigation.activeTab == .routine)
        #expect(navigation.createRoutineOnEntry)
        #expect(navigation.routineShortcutID == request.id)
        navigation.reconcile(features: expert)
        #expect(navigation.activeTab == .diary)
        #expect(!navigation.createRoutineOnEntry)
    }

    @Test func expiredAccessKeepsDiaryProfileAndClassicMealSearch() {
        let navigation = TrackerCoordinator()
        let limited = FeatureAccess(expert: true, routine: true, fullAccess: false)
        #expect(TrackerTab.allCases.filter { $0.isVisible(in: limited) } == [.diary, .profile])
        for shortcut: NutritionShortcut in [.weight, .voice, .barcode, .addRoutine, .routine, .water] {
            navigation.open(.init(shortcut: shortcut), features: limited)
            #expect(navigation.canPresentGoalSetup)
        }
        navigation.open(.init(shortcut: .more), features: limited)
        #expect(navigation.search?.entryPoint == .keyboard)
        navigation.open(.init(shortcut: .lunch), features: limited)
        #expect(navigation.search?.meal == .lunch)
    }

    @Test func disablingActionsClosesEditorsAndChecksPendingShortcutsAgain() {
        let navigation = TrackerCoordinator()
        let restricted = FeatureAccess(weight: false, voice: false, barcode: false, products: false, recipes: false)
        navigation.activeTab = .dashboard
        navigation.selectAction(.weight, day: .now, features: .init())
        navigation.reconcile(features: restricted)
        #expect(navigation.activeTab == .diary)
        #expect(navigation.sheet == nil)
        for action: TrackerQuickAction in [.weight, .voice, .barcode, .product, .recipe] {
            navigation.selectAction(action, day: .now, features: restricted)
            #expect(navigation.sheet == nil)
            #expect(navigation.search == nil)
        }
        navigation.sheet = .product
        navigation.open(.init(shortcut: .voice), features: .init())
        navigation.resumeAfterDismissal(features: restricted)
        #expect(navigation.sheet == nil)
        navigation.open(.init(shortcut: .barcode), features: .init())
        #expect(navigation.isEntryScannerVisible)
        navigation.reconcile(features: restricted)
        #expect(navigation.search == nil)
        #expect(!navigation.isEntryScannerVisible)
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
