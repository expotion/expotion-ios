import ActivityKit
import Foundation

struct NutritionSnapshot: Codable, Hashable, Sendable {
    let day: Date
    let calories: Double
    let calorieGoal: Double
    let protein: Double
    let proteinGoal: Double
    let fat: Double
    let fatGoal: Double
    let carbs: Double
    let carbGoal: Double
    var mode: NutritionGoalMode? = nil
    var upcomingRoutines: [String]? = nil
    var showsRoutineInActivity: Bool? = nil

    static let preview = Self(day: .now, calories: 1500, calorieGoal: 2000,
                              protein: 100, proteinGoal: 150, fat: 48, fatGoal: 67, carbs: 165, carbGoal: 250,
                              upcomingRoutines: ["Тренировка", "Читать 30 минут", "Подвести итоги дня"])
    static var empty: Self { empty(on: .now) }

    static func empty(on day: Date) -> Self {
        Self(day: day, calories: 0, calorieGoal: 0, protein: 0, proteinGoal: 0,
             fat: 0, fatGoal: 0, carbs: 0, carbGoal: 0)
    }

    var goalMode: NutritionGoalMode { mode ?? .maintain }
    var routineTitles: [String]? { showsRoutineInActivity == true ? upcomingRoutines ?? [] : nil }
    var calorieProgress: NutritionProgress { NutritionProgress(value: calories, goal: calorieGoal, mode: goalMode) }
}

enum NutritionGoalMode: String, Codable, CaseIterable, Hashable, Sendable {
    case lose, maintain, gain
}

struct NutritionProgress {
    let ratio: Double
    let mode: NutritionGoalMode

    init(value: Double, goal: Double, mode: NutritionGoalMode) {
        self.mode = mode
        guard value.isFinite, goal.isFinite, value > 0, goal > 0 else {
            ratio = 0
            return
        }
        ratio = min(value / goal, Double.greatestFiniteMagnitude)
    }

    var base: Double { min(ratio, 1) }
    var overflow: Double { min(max(ratio - 1, 0), 1) }
}

struct NutritionActivityAttributes: ActivityAttributes {
    typealias ContentState = NutritionSnapshot
}

enum NutritionSurfaceStore {
    static let group = "group.ru.expcalc.app.dev"
    private static let key = "nutrition.snapshot"

    static func load() -> NutritionSnapshot? {
        guard let data = UserDefaults(suiteName: group)?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(NutritionSnapshot.self, from: data)
    }

    static func save(_ snapshot: NutritionSnapshot?) {
        let defaults = UserDefaults(suiteName: group)
        if let snapshot, let data = try? JSONEncoder().encode(snapshot) {
            defaults?.set(data, forKey: key)
        } else {
            defaults?.removeObject(forKey: key)
        }
    }
}

enum NutritionShortcut: String {
    case meal, barcode, diary, routine
    case addRoutine = "add-routine"
    case weight, voice, breakfast, lunch, dinner, snack, water, more

    var url: URL { URL(string: "expotion-dev://\(rawValue)")! }

    init?(url: URL) {
        guard url.scheme == "expotion-dev", let host = url.host else { return nil }
        self.init(rawValue: host)
    }
}
