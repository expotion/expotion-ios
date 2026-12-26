import Foundation

struct GoalEstimate {
    enum Activity: Double, CaseIterable {
        case seated = 1.2, light = 1.375, active = 1.55, high = 1.725
        var title: String {
            switch self {
            case .seated: L("Сидячий день")
            case .light: L("Лёгкая активность")
            case .active: L("Средняя активность")
            case .high: L("Высокая активность")
            }
        }
        var detail: String {
            switch self {
            case .seated: L("Почти весь день сижу, без тренировок")
            case .light: L("1–3 лёгкие тренировки в неделю")
            case .active: L("3–5 тренировок в неделю")
            case .high: L("6–7 интенсивных тренировок в неделю")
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
        guard let value = DiaryDay.number(weight), weightRange.contains(value) else { return nil }
        return value
    }

    var growing: Bool { (10...18).contains(Int(age) ?? 0) }
    var weightRange: ClosedRange<Double> { growing ? 15...300 : 30...300 }

    // Health Canada, DRI Energy 2023, ages 9–13 and 14–18.
    // These equations include growth and activity, so no adult multiplier applies.
    private func growthEnergy(years: Int, cm: Double, kg: Double) -> Int {
        let terms: (base: Double, height: Double, weight: Double) = switch (female, activity) {
        case (false, .seated): (-447.51, 13.01, 13.15)
        case (false, .light): (19.12, 8.62, 20.28)
        case (false, .active): (-388.19, 12.66, 20.46)
        case (false, .high): (-671.75, 15.38, 23.25)
        case (true, .seated): (55.59, 8.43, 17.07)
        case (true, .light): (-297.54, 12.77, 14.73)
        case (true, .active): (-189.55, 11.74, 18.34)
        case (true, .high): (-709.59, 18.22, 14.25)
        }
        let growth: Double = years >= 14 ? 20 : (female ? 30 : 25)
        let ageTerm = Double(years) * (female ? -22.25 : 3.68)
        return Int((terms.base + ageTerm + cm * terms.height + kg * terms.weight + growth).rounded())
    }

    var inputHint: String? {
        if !(10...99).contains(Int(age) ?? 0) { return L("Укажите возраст от 10 до 99 лет.") }
        if (!height.isEmpty || known.isEmpty) && !(100...250).contains(DiaryDay.number(height) ?? 0) { return L("Укажите рост от 100 до 250 см.") }
        if kg == nil { return L("Укажите вес от %lld до 300 кг.", Int(weightRange.lowerBound)) }
        if maintenance == nil { return L("Укажите норму поддержания от 1 до 99 999 ккал.") }
        return nil
    }

    // Mifflin–St Jeor (PMID 2305711) estimates resting expenditure.
    // The activity factor and linear planning approximation are separate.
    var predicted: Int? {
        guard let kg, let cm = DiaryDay.number(height), (100...250).contains(cm),
              let years = Int(age), (10...99).contains(years) else { return nil }
        if growing { return growthEnergy(years: years, cm: cm, kg: kg) }
        let rest = 10 * kg + 6.25 * cm - 5 * Double(years) + (female ? -161 : 5)
        return Int((rest * activity.rawValue).rounded())
    }

    var maintenance: Int? {
        if known.isEmpty { return predicted }
        guard kg != nil, (10...99).contains(Int(age) ?? 0), height.isEmpty || predicted != nil else { return nil }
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
        // Distances from maintenance. The wide green bands give finer control.
        static let stops = [0.02, 0.23, 0.35, 0.44, 0.50]
        private var rates: [Double] { [0] + thresholds + [maximum] }
        private func interpolate(_ value: Double, from: [Double], to: [Double]) -> Double {
            guard value > from[0] else { return to[0] }
            for i in 1..<from.count where value <= from[i] {
                let fraction = (value - from[i-1]) / (from[i] - from[i-1])
                return to[i-1] + fraction * (to[i] - to[i-1])
            }
            return to[to.count - 1]
        }

        var sliderValue: Double {
            guard weekly != 0 else { return 0.5 }
            let distance = interpolate(abs(weekly), from: rates, to: Self.stops)
            return 0.5 + (gain ? distance : -distance)
        }

        static func rate(at position: Double, kg: Double) -> Double {
            let side = Pace(kg: kg, weekly: 0, gain: position > 0.5)
            let distance = abs(position - 0.5)
            guard distance > stops[0] + 1e-7 else { return 0 }
            let speed = side.interpolate(distance, from: stops, to: side.rates)
            return (side.gain ? 1 : -1) * max(0.01, (speed * 100).rounded() / 100)
        }
        var thresholds: [Double] { [1.0, 2, 3].map { kg * unit * $0 / 100 } }
        // Editorial intensity bands, not clinical thresholds.
        var band: Int {
            if weekly == 0 { return 0 }
            return 1 + thresholds.filter { abs(weekly) > $0 + 1e-8 }.count
        }
        var title: String {
            [L("Поддержание"), L("Комфортный темп"), L("Тяжёлый темп"),
             L("Безумный темп"), L("Вред для здоровья")][band]
        }
        var note: String {
            ["", L("Долго, но надёжно"), gain ? L("Придётся пихать в себя") : L("Есть риск отката"),
             gain ? L("Появятся растяжки") : L("Не стоит того"), L("Гарантированно")][band]
        }
    }
}
