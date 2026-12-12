import Foundation

extension HomeData {
    mutating func toggleRoutine(_ id: String) throws -> UUID {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { throw CancellationError() }
        let date = DiaryDay.key(day)
        var edits = pendingMarks ?? []
        let token: UUID
        let completed = tasks[index].completed
        if let i = edits.firstIndex(where: { $0.id == id && $0.date == date }) {
            edits[i].desired = !completed
            token = edits[i].token
        } else {
            let mark = PendingMark(id: id, date: date, confirmed: completed, desired: !completed)
            edits.append(mark)
            token = mark.token
        }
        tasks[index].completed = !completed
        pendingMarks = edits
        return token
    }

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
            let calendar = Calendar.current
            let monthStart = calendar.dateInterval(of: .month, for: day)?.start ?? day
            let monthKeys = (-5...0).map { offset in
                DiaryDay.key(calendar.date(byAdding: .month, value: offset, to: monthStart) ?? day).prefix(7)
            }
            let dayKeys = (-29...0).map { offset in
                DiaryDay.key(calendar.date(byAdding: .day, value: offset, to: day) ?? day)
            }
            let recent = valid.filter { $0.date >= dayKeys[0] }
            let days = Dictionary(grouping: recent, by: \.date)
            let months = Dictionary(grouping: valid.filter { $0.date.prefix(7) >= monthKeys[0] }) { $0.date.prefix(7) }
            var hours: [Int: [Weight]] = [:]
            for row in days[keys[6]] ?? [] {
                guard let time = row.time else { continue }
                let parts = time.split(separator: ":")
                guard parts.count == 2, let hour = Int(parts[0]), (0...23).contains(hour),
                      let minute = Int(parts[1]), (0...59).contains(minute) else { continue }
                hours[hour, default: []].append(row)
            }
            let daily = dayKeys.map { days[$0].flatMap(Self.meanWeight) }
            weights = Array(daily.suffix(7))
            dailyWeights = daily
            hourlyWeights = (0..<24).map { hours[$0].flatMap(Self.meanWeight) }
            monthlyWeights = monthKeys.map { months[$0].flatMap(Self.meanWeight) }
        }
    }

    private static func meanWeight(_ rows: [Weight]) -> Double? {
        let mean = rows.reduce(0.0) { $0 + $1.kg } / Double(rows.count)
        return mean.isFinite ? mean : nil
    }

    private static func calories(_ entries: [Entry]) -> Double {
        let total = entries.reduce(0.0) { $0 + ($1.product.diaryNutrient(\.caloriesPer100g, grams: $1.grams) ?? 0) }
        return total.isFinite ? total : 0
    }
}
