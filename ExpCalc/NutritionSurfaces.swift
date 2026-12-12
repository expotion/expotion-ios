import ActivityKit
import Foundation
import WidgetKit

@MainActor
@Observable
final class NutritionSurfaces {
    private let lastStartedKey = "expcalc.nutritionActivity.lastStarted"
    private(set) var error: String?
    private var retired = false

    func refresh(api: APIClient, liveEnabled: Bool, isProMode: Bool) async {
        guard !retired else { return }
        let day = Calendar.current.startOfDay(for: .now)
        let key = DiaryDay.key(day)
        if !liveEnabled { await endActivities() }

        async let nutrition = loadNutrition(api: api, day: day, date: key)
        async let routines = loadRoutines(api: api, date: key)
        let (latest, upcoming) = await (nutrition, routines)
        guard !Task.isCancelled, !retired, Calendar.current.isDateInToday(day) else { return }

        let stored = NutritionSurfaceStore.load()
        let cached = stored.flatMap { Calendar.current.isDate($0.day, inSameDayAs: day) ? $0 : nil }
        var snapshot = latest ?? cached ?? .empty(on: day)
        snapshot.upcomingRoutines = upcoming ?? cached?.upcomingRoutines
        snapshot.showsRoutineInActivity = isProMode
        if snapshot != stored {
            NutritionSurfaceStore.save(snapshot)
            WidgetCenter.shared.reloadAllTimelines()
        }
        if liveEnabled {
            if latest != nil || snapshot.calorieGoal > 0 {
                await updateActivity(snapshot)
            } else {
                error = "Не удалось загрузить КБЖУ для эфира активности."
            }
        }
    }

    private func loadNutrition(api: APIClient, day: Date, date: String) async -> NutritionSnapshot? {
        async let entries = api.entries(date: date)
        async let goals = api.goals(date: date)
        return try? await makeSnapshot(day: day, entries: entries, goals: goals.daily)
    }

    private func loadRoutines(api: APIClient, date: String) async -> [String]? {
        guard let days = try? await api.routineDays(from: date, to: date) else { return nil }
        return days.first(where: { $0.date == date })?.items
            .filter { !$0.completed }.prefix(4).map { String($0.title.prefix(120)) } ?? []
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
