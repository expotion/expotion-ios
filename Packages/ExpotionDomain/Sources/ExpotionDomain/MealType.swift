import Foundation

public enum MealType: String, Codable, CaseIterable, Sendable, Hashable {
    case breakfast, lunch, dinner, snack

    public var title: String {
        switch self {
        case .breakfast: NSLocalizedString("Завтрак", comment: "Meal")
        case .lunch: NSLocalizedString("Обед", comment: "Meal")
        case .dinner: NSLocalizedString("Ужин", comment: "Meal")
        case .snack: NSLocalizedString("Перекус", comment: "Meal")
        }
    }

    public static func inferred(at date: Date) -> MealType {
        allCases[MealSchedule.index(at: date)]
    }
}

/// Intervals begin at local time. Overnight entries are snacks.
public enum MealSchedule {
    public static let transitions = [4, 12, 17, 22]

    public static func index(at date: Date, calendar: Calendar = .current) -> Int {
        let hour = calendar.component(.hour, from: date)
        return zip(transitions, transitions.dropFirst()).enumerated()
            .first { $0.element.0 <= hour && hour < $0.element.1 }?.offset ?? 3
    }
}

public extension Entry {
    var resolvedMeal: MealType? {
        if let mealType { return mealType }
        guard let createdAt else { return nil }
        let timestamp = (try? Date(createdAt, strategy: .iso8601))
            ?? (try? Date(createdAt, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        return timestamp.map(MealType.inferred(at:))
    }
}
