import ActivityKit
import Foundation
import WidgetKit

@MainActor
@Observable
final class NutritionSurfaces {
    private let lastStartedKey = "expcalc.nutritionActivity.lastStarted"
    private(set) var error: String?
    private var retired = false

    func refresh(api: APIClient, liveEnabled: Bool) async {
        guard !retired else { return }
        let day = Calendar.current.startOfDay(for: .now)
        let key = DiaryDay.key(day)
        if !liveEnabled { await endActivities() }
        do {
            async let entries = api.entries(date: key)
            async let goals = api.goals(date: key)
            let snapshot = try await makeSnapshot(day: day, entries: entries, goals: goals.daily)
            try Task.checkCancellation()
            guard !retired, Calendar.current.isDateInToday(day) else { return }
            if snapshot != NutritionSurfaceStore.load() {
                NutritionSurfaceStore.save(snapshot)
                WidgetCenter.shared.reloadAllTimelines()
            }
            if liveEnabled { await updateActivity(snapshot) }
        } catch where !Task.isCancelled {
            if liveEnabled {
                self.error = "Не удалось загрузить КБЖУ для эфира активности."
            }
        } catch {}
    }

    func resetActivityPreference() {
        UserDefaults.standard.removeObject(forKey: lastStartedKey)
        error = nil
    }

    func signOut() {
        retired = true
        resetActivityPreference()
        NutritionSurfaceStore.save(nil)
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
        let staleDate = Calendar.current.date(byAdding: .day, value: 1, to: snapshot.day)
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
