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

    static let preview = Self(day: .now, calories: 1500, calorieGoal: 2000,
                              protein: 100, proteinGoal: 150, fat: 48, fatGoal: 67, carbs: 165, carbGoal: 250)
    static var empty: Self {
        Self(day: .now, calories: 0, calorieGoal: 0, protein: 0, proteinGoal: 0,
             fat: 0, fatGoal: 0, carbs: 0, carbGoal: 0)
    }

    var calorieFraction: Double { Self.fraction(calories, calorieGoal) }

    static func fraction(_ value: Double, _ goal: Double) -> Double {
        guard value.isFinite, goal.isFinite, goal > 0 else { return 0 }
        return min(1, max(0, value / goal))
    }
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
    case meal, barcode, diary

    var url: URL { URL(string: "expotion-dev://\(rawValue)")! }

    init?(url: URL) {
        guard url.scheme == "expotion-dev", let host = url.host else { return nil }
        self.init(rawValue: host)
    }
}
