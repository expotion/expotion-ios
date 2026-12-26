import Foundation

enum WidgetFormat {
    static func integer(_ value: Double) -> String {
        diaryNumber(value, digits: 0...0)
    }

    static func weekday(_ index: Int, ending end: Date) -> String {
        let date = Calendar.current.date(byAdding: .day, value: index - 6, to: end) ?? end
        return date.formatted(.dateTime.locale(Locale.current).weekday(.abbreviated))
    }
}

extension HomeEntry {
    var calorieBalance: String {
        let delta = nutrition.calorieGoal - nutrition.calories
        return delta >= 0 ? L("Осталось %@ ккал", WidgetFormat.integer(delta)) : L("Сверх цели %@ ккал", WidgetFormat.integer(-delta))
    }

    var mealTotal: String {
        let meal = data.meals[mealIndex]
        return meal.names.isEmpty ? L("Нет записей") : L("%@ ккал", WidgetFormat.integer(meal.calories))
    }
}
