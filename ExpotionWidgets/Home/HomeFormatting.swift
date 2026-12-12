import Foundation

enum WidgetFormat {
    static func integer(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)))
    }

    static func weekday(_ index: Int, ending end: Date) -> String {
        let date = Calendar.current.date(byAdding: .day, value: index - 6, to: end) ?? end
        return date.formatted(.dateTime.locale(Locale(identifier: "ru_RU")).weekday(.abbreviated))
    }
}

extension HomeEntry {
    var calorieBalance: String {
        let delta = nutrition.calorieGoal - nutrition.calories
        return delta >= 0 ? "Осталось \(WidgetFormat.integer(delta)) ккал" : "Сверх цели \(WidgetFormat.integer(-delta)) ккал"
    }

    var mealTotal: String {
        let meal = data.meals[mealIndex]
        return meal.names.isEmpty ? "Нет записей" : "\(WidgetFormat.integer(meal.calories)) ккал"
    }
}
