import Foundation

extension HomeData {
    mutating func updateWater(userID: String?, defaults: UserDefaults = .standard) {
        struct Portion: Decodable { let milliliters: Int }
        let prefix = "expcalc.water.\(userID ?? "local")"
        let goal = defaults.integer(forKey: "\(prefix).goal")
        waterGoal = goal > 0 ? Double(goal) : 2_000
        let key = "\(prefix).entries.\(DiaryDay.key(day))"
        let portions = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Portion].self, from: $0) }
        water = portions?.reduce(0.0) { $0 + Double($1.milliliters) } ?? 0
    }

    mutating func updateMeals(_ entries: [Entry]) {
        let groups = Dictionary(grouping: entries) { $0.resolvedMeal ?? .breakfast }
        meals = MealType.allCases.map { meal in
            let rows = groups[meal] ?? []
            return HomeMeal(calories: Self.calories(rows), names: rows.prefix(4).map { String($0.product.name.prefix(60)) })
        }
        week[6] = entries.isEmpty ? nil : Self.calories(entries)
    }

    var days: [String] {
        (-6...0).map { DiaryDay.key(Calendar.current.date(byAdding: .day, value: $0, to: day) ?? day) }
    }

    mutating func updateHistory(entries: [Entry]?, measurements: [Weight]?) {
        let keys = days
        if let entries {
            let grouped = Dictionary(grouping: entries, by: \.date)
            for i in 0..<6 { week[i] = grouped[keys[i]].map(Self.calories) }
        }
        if let measurements {
            let valid = measurements.filter { $0.kg.isFinite && $0.kg > 0 && $0.date <= keys[6] }
            hasWeight = !valid.isEmpty
            let grouped = Dictionary(grouping: valid.filter { $0.date >= keys[0] }, by: \.date)
            weights = keys.map { key in
                guard let rows = grouped[key] else { return nil }
                let mean = rows.reduce(0.0) { $0 + $1.kg } / Double(rows.count)
                return mean.isFinite ? mean : nil
            }
        }
    }

    private static func calories(_ entries: [Entry]) -> Double {
        let total = entries.reduce(0.0) { $0 + ($1.product.diaryNutrient(\.caloriesPer100g, grams: $1.grams) ?? 0) }
        return total.isFinite ? total : 0
    }
}
