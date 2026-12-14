import ActivityKit
import Foundation
import WidgetKit

@MainActor
@Observable
final class NutritionSurfaces {
    private let lastStartedKey = "expcalc.nutritionActivity.lastStarted"
    private(set) var error: String?
    private var retired = false

    private var lastHistory: (day: Date, weight: Bool, revision: Int, fetched: Date)?

    func refresh(api: APIClient, liveEnabled: Bool, isProMode: Bool, revision: Int = 0, features: FeatureAccess = FeatureAccess()) async {
        guard !retired else { return }
        let day = Calendar.current.startOfDay(for: .now)
        let key = DiaryDay.key(day)
        let permissions = WidgetFeatures(
            fullAccess: features.fullAccess, weight: features.weight, routine: features.routine,
            voice: features.voice, barcode: features.barcode,
            more: features.products || features.recipes || features.weight || features.barcode || features.voice,
            expiresAt: features.expiresAt
        ).at(.now)
        // Apply revocations even when the network is down or the next refresh is cancelled.
        if var existing = HomeData.load(), existing.features != permissions {
            existing.features = permissions
            existing.expert = isProMode
            HomeData.save(existing)
            if var current = NutritionSurfaceStore.load() {
                current.features = permissions
                current.showsRoutineInActivity = permissions.routine
                if !permissions.routine { current.upcomingRoutines = nil }
                NutritionSurfaceStore.save(current)
            }
            WidgetCenter.shared.reloadAllTimelines()
        }
        if !liveEnabled { await endActivities() }

        async let entryRequest = try? api.diaryRepository.entries(date: key)
        async let goalRequest = try? api.goalsRepository.goals(date: key)
        let completionRevision = HomeActionsHandler.completionRevision
        async let routineRequest: [RoutineDay]? = permissions.routine ? try? api.routineRepository.routineDays(from: key, to: key) : nil
        let (entries, goals, routines) = await (entryRequest, goalRequest, routineRequest)
        guard !Task.isCancelled, !retired, Calendar.current.isDateInToday(day) else { return }

        let stored = NutritionSurfaceStore.load()
        let cached = stored.flatMap { Calendar.current.isDate($0.day, inSameDayAs: day) ? $0 : nil }
        let previous = HomeData.load()
        var home = previous?.rolled(to: day) ?? .empty(on: day)
        home.expert = isProMode
        home.features = permissions
        home.updateWater(userID: api.userID)
        var snapshot = cached ?? .empty(on: day)
        if let entries {
            home.updateMeals(entries)
            if let goals {
                snapshot = makeSnapshot(day: day, entries: entries, goals: goals.daily)
            }
        }
        if !permissions.routine {
            home.tasks = []
            snapshot.upcomingRoutines = nil
        } else if let routines, completionRevision == HomeActionsHandler.completionRevision {
            let items = routines.first { $0.date == key }?.items ?? []
            home.tasks = items.map { HomeTask(id: $0.id, title: String($0.title.prefix(120)), completed: $0.completed) }
            snapshot.upcomingRoutines = home.upcomingRoutineTitles
        } else {
            snapshot.upcomingRoutines = cached?.upcomingRoutines
        }
        snapshot.showsRoutineInActivity = permissions.routine
        snapshot.features = permissions
        if snapshot != stored || home != previous {
            if snapshot != stored { NutritionSurfaceStore.save(snapshot) }
            if home != previous { HomeData.save(home) }
            WidgetCenter.shared.reloadAllTimelines()
        }
        if liveEnabled {
            if (entries != nil && goals != nil) || snapshot.calorieGoal > 0 {
                await updateActivity(snapshot)
            } else {
                error = "Не удалось загрузить КБЖУ для эфира активности."
            }
        }
        // A slow history fetch must never delay the current totals or Live Activity.
        guard !Task.isCancelled, !retired else { return }
        if let lastHistory, lastHistory.day == day, lastHistory.weight == permissions.weight,
           lastHistory.revision == revision, Date.now.timeIntervalSince(lastHistory.fetched) < 300 { return }

        let keys = home.days
        async let historyRequest = try? api.diaryRepository.entries(from: keys[0], to: keys[5])
        async let weightRequest: [Weight]? = permissions.weight ? try? api.weightRepository.weights(timed: true) : nil
        let (history, weights) = await (historyRequest, weightRequest)
        guard !Task.isCancelled, !retired, Calendar.current.isDateInToday(day),
              let saved = HomeData.load(), saved.sessionID == home.sessionID, saved.day == day else { return }
        if history != nil && (!permissions.weight || weights != nil) { lastHistory = (day, permissions.weight, revision, .now) }
        var updated = saved
        updated.updateHistory(entries: history, measurements: weights)
        if updated != saved {
            HomeData.save(updated)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    func refreshWater(userID: String?) {
        guard !retired, let previous = HomeData.load() else { return }
        var home = previous.rolled(to: .now)
        home.updateWater(userID: userID)
        guard home != previous else { return }
        HomeData.save(home)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func resetActivityPreference() {
        UserDefaults.standard.removeObject(forKey: lastStartedKey)
        error = nil
    }

    func signOut() {
        retired = true
        resetActivityPreference()
        NutritionSurfaceStore.save(nil)
        HomeData.save(nil)
        RoutineInbox.shared?.clear()
        WidgetCenter.shared.reloadAllTimelines()
        let previous = Set(Activity<NutritionActivityAttributes>.activities.map(\.id))
        Task { await endActivities(ids: previous) }
    }

    private func endActivities(ids: Set<String>? = nil) async {
        for activity in Activity<NutritionActivityAttributes>.activities where ids?.contains(activity.id) ?? true {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    private func updateActivity(_ snapshot: NutritionSnapshot) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            error = "Включи эфиры активности для Expotion в системных настройках iOS."
            return
        }
        error = nil
        let key = DiaryDay.key(snapshot.day)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: snapshot.day) ?? .distantFuture
        let staleDate = min(tomorrow, snapshot.features?.expiresAt ?? .distantFuture)
        let content = ActivityContent(state: snapshot, staleDate: staleDate)
        var current: Activity<NutritionActivityAttributes>?
        for activity in Activity<NutritionActivityAttributes>.activities {
            if activity.content.state.day == snapshot.day, current == nil {
                current = activity
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        guard !retired, !Task.isCancelled else { return }
        if let current {
            let previous = current.content.state
            guard previous != snapshot else { return }
            let reachedGoal = snapshot.calorieGoal > 0 && previous.calories < snapshot.calorieGoal
                && snapshot.calories >= snapshot.calorieGoal
            let alert = reachedGoal
                ? AlertConfiguration(title: "Цель по калориям достигнута", body: "Итоги дня обновлены в эфире Expotion.", sound: .default)
                : nil
            await current.update(content, alertConfiguration: alert)
            return
        }
        guard UserDefaults.standard.string(forKey: lastStartedKey) != key else { return }
        do {
            _ = try Activity.request(attributes: NutritionActivityAttributes(), content: content)
            UserDefaults.standard.set(key, forKey: lastStartedKey)
        } catch {
            self.error = "Не удалось запустить эфир активности. Проверь системные настройки iOS."
        }
    }

    private func makeSnapshot(day: Date, entries: [Entry], goals: Goals) -> NutritionSnapshot {
        func total(_ field: KeyPath<Product, Double?>) -> Double {
            let value = entries.reduce(0) { $0 + ($1.product.diaryNutrient(field, grams: $1.grams) ?? 0) }
            return value.isFinite ? value : 0
        }
        return NutritionSnapshot(
            day: day, calories: total(\.caloriesPer100g), calorieGoal: goals.cal,
            protein: total(\.proteinPer100g), proteinGoal: goals.prot,
            fat: total(\.fatPer100g), fatGoal: goals.fat,
            carbs: total(\.carbsPer100g), carbGoal: goals.carb, mode: goals.goalMode
        )
    }
}
