import ExpotionDomain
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
    var features: WidgetFeatures? = nil

    static let preview = Self(day: .now, calories: 1500, calorieGoal: 2000,
                              protein: 100, proteinGoal: 150, fat: 48, fatGoal: 67, carbs: 165, carbGoal: 250,
                              upcomingRoutines: [L("Тренировка"), L("Читать 30 минут"), L("Подвести итоги дня")])
    static var empty: Self { empty(on: .now) }

    static func empty(on day: Date) -> Self {
        Self(day: day, calories: 0, calorieGoal: 0, protein: 0, proteinGoal: 0,
             fat: 0, fatGoal: 0, carbs: 0, carbGoal: 0)
    }

    var goalMode: NutritionGoalMode { mode ?? .maintain }
    var routineTitles: [String]? { showsRoutineInActivity == true && features?.routine != false ? upcomingRoutines ?? [] : nil }
    var calorieProgress: NutritionProgress { NutritionProgress(value: calories, goal: calorieGoal, mode: goalMode) }
}

typealias NutritionGoalMode = ExpotionDomain.NutritionGoalMode
typealias NutritionProgress = ExpotionDomain.NutritionProgress

struct NutritionActivityAttributes: ActivityAttributes {
    typealias ContentState = NutritionSnapshot
}

enum NutritionSurfaceStore {
    static let group: String = {
        guard let identifier = Bundle.main.object(forInfoDictionaryKey: "ExpotionAppGroup") as? String,
              !identifier.isEmpty else {
            preconditionFailure("Missing ExpotionAppGroup in Info.plist")
        }
        return identifier
    }()
    private static let key = AppEnvironment.key("nutrition.snapshot")

    private static let widgetsKey = AppEnvironment.key("nutrition.widgetsEnabled")

    // Shared by the app and widget actions. Live Activities use the same
    // nutrition snapshots, so disabling widgets must not clear those.
    static var widgetsEnabled: Bool {
        get { UserDefaults(suiteName: group)?.object(forKey: widgetsKey) as? Bool ?? true }
        set { UserDefaults(suiteName: group)?.set(newValue, forKey: widgetsKey) }
    }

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

    private static let scheme = Bundle.main.object(forInfoDictionaryKey: "ExpotionURLScheme") as? String ?? "expotion-dev"

    var url: URL { URL(string: "\(Self.scheme)://\(rawValue)")! }

    init?(url: URL) {
        guard url.scheme == Self.scheme, let host = url.host else { return nil }
        self.init(rawValue: host)
    }
}
