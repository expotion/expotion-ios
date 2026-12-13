import Foundation

struct GoalEstimate {
    enum Activity: Double, CaseIterable {
        case seated = 1.2, light = 1.375, active = 1.55, high = 1.725
        var title: String {
            switch self {
            case .seated: "Сидячий день"
            case .light: "Лёгкая активность"
            case .active: "Средняя активность"
            case .high: "Высокая активность"
            }
        }
        var detail: String {
            switch self {
            case .seated: "Почти весь день сижу, без тренировок"
            case .light: "1–3 лёгкие тренировки в неделю"
            case .active: "3–5 тренировок в неделю"
            case .high: "6–7 интенсивных тренировок в неделю"
            }
        }
    }

    var female = false
    var height = ""
    var age = ""
    var weight = ""
    var known = ""
    var activity = Activity.seated

    var kg: Double? {
        guard let value = DiaryDay.number(weight), (30...300).contains(value) else { return nil }
        return value
    }

    // Mifflin–St Jeor (PMID 2305711) estimates resting expenditure.
    // The activity factor and linear planning approximation are separate.
    var predicted: Int? {
        guard let kg, let cm = DiaryDay.number(height), (100...250).contains(cm),
              let years = Int(age), (19...99).contains(years) else { return nil }
        let rest = 10 * kg + 6.25 * cm - 5 * Double(years) + (female ? -161 : 5)
        return Int((rest * activity.rawValue).rounded())
    }

    var maintenance: Int? {
        guard let predicted else { return nil }
        if known.isEmpty { return predicted }
        guard let n = Int(known), (1...99999).contains(n) else { return nil }
        return n
    }

    static let dailyPerWeeklyKg = 7700.0 / 7

    struct Pace {
        let kg: Double
        let weekly: Double
        let gain: Bool
        var percent: Double { abs(weekly) * 100 / kg }
        var unit: Double { gain ? 0.25 : 0.5 }
        var maximum: Double { max(gain ? 0.5 : 1, ceil(kg * unit * 0.8) / 20) }
        var thresholds: [Double] { [1.0, 2, 3].map { kg * unit * $0 / 100 } }
        // Editorial intensity bands, not clinical thresholds.
        var band: Int {
            if weekly == 0 { return 0 }
            return 1 + thresholds.filter { abs(weekly) > $0 + 1e-8 }.count
        }
        var title: String {
            [gain ? "Без набора" : "Без снижения", "Комфортный темп", "Тяжёлый темп",
             "Безумный темп", "Вред для здоровья"][band]
        }
        var note: String {
            ["", "Долго, но надёжно", gain ? "Придётся пихать в себя" : "Есть риск отката",
             gain ? "Появятся растяжки" : "Не стоит того", "Гарантированно"][band]
        }
        func days(to target: Double?) -> Int? {
            guard abs(weekly) >= 0.01 else { return nil }
            let delta = target.map { $0 - kg } ?? (gain ? 1 : -1)
            guard delta * weekly > 0 else { return nil }
            return Int(ceil(abs(delta / weekly) * 7 - 1e-8))
        }
    }
}
