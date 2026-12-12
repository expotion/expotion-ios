import Foundation

enum MealType: String, Codable, CaseIterable, Sendable, Hashable {
    case breakfast, lunch, dinner

    var title: String {
        switch self {
        case .breakfast: "Завтрак"
        case .lunch: "Обед"
        case .dinner: "Ужин"
        }
    }

    static func inferred(at date: Date) -> MealType {
        switch Calendar.current.component(.hour, from: date) {
        case ..<12: .breakfast
        case ..<17: .lunch
        default: .dinner
        }
    }
}

extension Entry {
    var resolvedMeal: MealType? {
        if let mealType { return mealType }
        guard let createdAt else { return nil }
        let timestamp = (try? Date(createdAt, strategy: .iso8601))
            ?? (try? Date(createdAt, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        return timestamp.map(MealType.inferred(at:))
    }
}
