import Foundation

enum HomeWeightPeriod: String, CaseIterable, Sendable {
    case day, week, month, sixMonths
}

struct HomeMeal: Codable, Hashable, Sendable {
    var calories: Double = 0
    var names: [String] = []
}

struct HomeTask: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let title: String
    var completed: Bool
}

struct PendingMark: Codable, Hashable, Sendable {
    var token = UUID()
    let id: String
    let date: String
    var confirmed: Bool
    var desired: Bool
}

// Only effective capabilities are shared with WidgetKit, never profile identifiers.
struct WidgetFeatures: Codable, Hashable, Sendable {
    let fullAccess: Bool
    let weight: Bool
    let routine: Bool
    let voice: Bool
    let barcode: Bool
    let more: Bool
    let expiresAt: Date?
    var water: Bool? // Older widget snapshots had water enabled whenever access was active.

    func at(_ date: Date) -> Self {
        guard fullAccess, expiresAt.map({ date < $0 }) ?? true else {
            return Self(fullAccess: false, weight: false, routine: false, voice: false,
                        barcode: false, more: false, expiresAt: expiresAt)
        }
        return self
    }
}

// Kept separate from the size-limited ActivityKit payload. No account credentials.
struct HomeData: Codable, Hashable, Sendable {
    var sessionID = UUID()
    var day: Date
    var expert = false
    var features: WidgetFeatures?
    var allowsRoutine: Bool { features?.routine ?? expert }
    var allowsWater: Bool { features?.fullAccess != false && features?.water != false }
    var allowsWeight: Bool { features?.weight ?? true }
    var meals = Array(repeating: HomeMeal(), count: 4)
    // Oldest to newest. A day without records is different from a logged zero.
    var week = [Double?](repeating: nil, count: 7)
    var weights = [Double?](repeating: nil, count: 7)
    // Optional so an installed widget can still read a snapshot from the previous release.
    var hourlyWeights: [Double?]?
    var dailyWeights: [Double?]?
    var monthlyWeights: [Double?]?
    var hasWeight = false
    var water: Double = 0
    var waterGoal: Double = 2_000
    var tasks: [HomeTask] = []
    var pendingMarks: [PendingMark]?

    static let activityTaskLimit = 4

    var upcomingRoutineTitles: [String] {
        tasks.lazy.filter { !$0.completed }.prefix(Self.activityTaskLimit).map(\.title)
    }

    static var preview: Self {
        Self(day: Calendar.current.startOfDay(for: .now), expert: true, meals: [
            HomeMeal(calories: 428, names: [L("Омлет с овощами"), L("Банан")]),
            HomeMeal(calories: 520, names: [L("Гречка с курицей")]),
            HomeMeal(calories: 392, names: [L("Рис с лососем")]),
            HomeMeal(calories: 160, names: [L("Греческий йогурт")])
        ], week: [1720, 1950, 1420, 1900, 1660, 1850, 1500],
        weights: [76.3, 76.1, 76.2, 75.8, 75.9, 75.7, 75.5], hasWeight: true, water: 1250,
        tasks: [HomeTask(id: "walk", title: L("Прогулка 20 минут"), completed: true),
                HomeTask(id: "workout", title: L("Тренировка"), completed: false)])
    }

    static func empty(on day: Date) -> Self {
        Self(day: Calendar.current.startOfDay(for: day))
    }

    func weightSeries(_ period: HomeWeightPeriod) -> [Double?] {
        switch period {
        case .day:
            if let hourlyWeights, hourlyWeights.count == 24 { return hourlyWeights }
            return Array(repeating: nil, count: 24)
        case .week:
            return weights
        case .month:
            if let dailyWeights, dailyWeights.count == 30 { return dailyWeights }
            return Array(repeating: nil, count: 23) + weights
        case .sixMonths:
            if let monthlyWeights, monthlyWeights.count == 6 { return monthlyWeights }
            return Array(repeating: nil, count: 6)
        }
    }

    func rolled(to date: Date) -> Self {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: date)
        let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: today).day ?? 7
        guard offset != 0 else {
            var current = self
            current.features = features?.at(date)
            return current
        }
        var result = Self(sessionID: sessionID, day: today, expert: expert, hasWeight: hasWeight, waterGoal: waterGoal)
        result.features = features?.at(date)
        result.pendingMarks = pendingMarks
        if (1..<30).contains(offset) {
            result.dailyWeights = Array(weightSeries(.month).dropFirst(offset)) + Array(repeating: nil, count: offset)
        }
        let start = calendar.dateInterval(of: .month, for: day)?.start ?? day
        let months = calendar.dateComponents([.month], from: start, to: today).month ?? 6
        if offset > 0, (0..<6).contains(months), let monthlyWeights {
            result.monthlyWeights = Array(monthlyWeights.dropFirst(months)) + Array(repeating: nil, count: months)
        }
        if (1..<7).contains(offset) {
            for i in offset..<7 {
                result.week[i - offset] = week[i]
                result.weights[i - offset] = weights[i]
            }
        }
        return result
    }

    private static let key = AppEnvironment.key("home.widget.snapshot")

    static func load() -> Self? {
        guard let data = UserDefaults(suiteName: NutritionSurfaceStore.group)?.data(forKey: key),
              let value = try? JSONDecoder().decode(Self.self, from: data),
              value.meals.count == 4, value.week.count == 7, value.weights.count == 7 else { return nil }
        return value
    }

    static func save(_ value: Self?) {
        let defaults = UserDefaults(suiteName: NutritionSurfaceStore.group)
        guard let value else {
            defaults?.removeObject(forKey: key)
            return
        }
        if let data = try? JSONEncoder().encode(value) {
            defaults?.set(data, forKey: key)
        }
    }
}
