import Foundation

enum MealType: String, Codable, CaseIterable, Sendable, Hashable {
    case breakfast, lunch, dinner, snack

    var title: String {
        switch self {
        case .breakfast: "Завтрак"
        case .lunch: "Обед"
        case .dinner: "Ужин"
        case .snack: "Перекус"
        }
    }

    static func inferred(at date: Date) -> MealType {
        switch Calendar.current.component(.hour, from: date) {
        case 4..<12: .breakfast
        case 12..<17: .lunch
        case 17..<22: .dinner
        default: .snack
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
