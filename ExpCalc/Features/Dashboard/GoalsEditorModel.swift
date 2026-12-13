import Foundation
import Observation

protocol DashboardGoalsWriting: Sendable {
    func saveGoals(_ goals: Goals) async throws -> Goals
}

extension GoalsRepository: DashboardGoalsWriting {}

@MainActor @Observable
final class GoalsEditorModel {
    enum Step { case welcome, parameters, editor }
    enum Field: String, CaseIterable {
        case calories, protein, fat, carbs
        var factor: Int {
            switch self {
            case .calories: -1
            case .fat: 9
            default: 4
            }
        }
        var title: String {
            switch self {
            case .calories: "Калории"
            case .protein: "Белки"
            case .fat: "Жиры"
            case .carbs: "Углеводы"
            }
        }
    }

    var step: Step
    var calories: String
    var protein: String
    var fat: String
    var carbs: String
    var target: String
    var mode: NutritionGoalMode
    var params = GoalEstimate()
    var derived: Field?
    var calculated = false
    var issue: String?
    var estimateUnavailable = false
    private(set) var saving = false
    private var weekly: Double?
    private var lastLoss = 0.4
    private var lastGain = 0.2
    private let initial: Goals
    let onboarding: Bool

    init(goals: Goals, onboarding: Bool = false) {
        self.onboarding = onboarding
        initial = goals
        step = onboarding ? .welcome : .editor
        calories = onboarding ? "" : Self.text(goals.cal)
        protein = onboarding ? "" : Self.text(goals.prot)
        fat = onboarding ? "" : Self.text(goals.fat)
        carbs = onboarding ? "" : Self.text(goals.carb)
        mode = goals.goalMode
        target = goals.targetWeightKg.map(Self.text) ?? ""
        weekly = goals.weeklyChangeKg
        if let weekly, weekly < 0 { lastLoss = -weekly }
        if let weekly, weekly > 0 { lastGain = weekly }
    }

    nonisolated static func text(_ n: Double) -> String {
        n.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }

    subscript(field: Field) -> String {
        get {
            switch field {
            case .calories: calories
            case .protein: protein
            case .fat: fat
            case .carbs: carbs
            }
        }
        set {
            switch field {
            case .calories: calories = newValue
            case .protein: protein = newValue
            case .fat: fat = newValue
            case .carbs: carbs = newValue
            }
        }
    }

    // Hundredths keep rounding and validation identical for manual and automatic input.
    private func hundredths(_ field: Field) -> Int? {
        let raw = self[field]
        guard let n = DiaryDay.number(raw), n >= 0, n <= 99999,
              n == n.rounded() || field != .calories,
              abs(n * 100 - (n * 100).rounded()) < 1e-7 else { return nil }
        return Int((n * 100).rounded())
    }

    private func sum(excluding omitted: Field? = nil) -> Int? {
        var total = 0
        for field in Field.allCases where field != omitted {
            guard let amount = hundredths(field) else { return nil }
            total += field.factor * amount
        }
        return total
    }

    func edit(_ field: Field, _ value: String) {
        if let derived, derived != field { self[derived] = "" }
        derived = nil
        self[field] = value
        let missing = Field.allCases.filter { self[$0].isEmpty }
        if missing.count == 1, let empty = missing.first, empty != field,
           let total = sum(excluding: empty), -total * empty.factor >= 0 {
            derived = empty
            self[empty] = empty == .calories ? String((total + 99) / 100)
                : Self.text(Double(-total / empty.factor) / 100)
        }
        estimateUnavailable = false
        if calculated, let base = params.maintenance, let n = Int(calories), (1...99999).contains(n), mode != .maintain {
            let change = (Double(n - base) / 11).rounded() / 100
            let limit = pace?.maximum ?? 0
            weekly = abs(change) <= limit && (mode == .gain ? change >= 0 : change <= 0) ? change : nil
        } else if field == .calories && !calculated && Int(calories).map(Double.init) != initial.cal {
            weekly = nil
        }
    }

    var difference: Double? { sum().map { Double(-$0) / 100 } }
    var targetKg: Double? { DiaryDay.number(target) }
    var targetIssue: String? {
        if target.isEmpty { return nil }
        guard let t = targetKg, (30...300).contains(t), abs(t*100 - (t*100).rounded()) < 1e-7 else {
            return "Укажите вес от 30 до 300 кг с точностью до сотых."
        }
        if calculated, let w = params.kg {
            if mode == .gain && t <= w { return "Для набора укажите вес выше текущего." }
            if mode == .lose && t >= w { return "Для снижения укажите вес ниже текущего." }
            if mode == .maintain && t != w { return "Для изменения веса выберите набор или похудение." }
        }
        return nil
    }

    var pace: GoalEstimate.Pace? {
        guard calculated, mode != .maintain, let w = params.kg else { return nil }
        return .init(kg: w, weekly: weekly ?? 0, gain: mode == .gain)
    }
    var savedRate: Double? { weekly }
    func selectMode(_ new: NutritionGoalMode) {
        guard new != mode else { return }
        mode = new
        weekly = nil
        if calculated { calculate() }
    }

    func calculate(rate: Double? = nil) {
        guard let base = params.maintenance, let w = params.kg else { return }
        calculated = true
        let gain = mode == .gain
        let cap = GoalEstimate.Pace(kg: w, weekly: 0, gain: gain).maximum
        let value = (min(cap, rate ?? (gain ? lastGain : lastLoss)) * 100).rounded() / 100
        if gain { lastGain = value } else if mode == .lose { lastLoss = value }
        weekly = mode == .maintain ? 0 : (gain ? value : -value)
        let n = base + Int(((weekly ?? 0) * GoalEstimate.dailyPerWeeklyKg).rounded())
        estimateUnavailable = n < 1000
        derived = nil
        if estimateUnavailable {
            calories = ""; protein = ""; fat = ""; carbs = ""
        } else {
            calories = String(n)
            balance(reset: true)
        }
        step = .editor
    }

    func balance(reset: Bool = false) {
        guard let n = hundredths(.calories), n > 0 else { return }
        let energy = n + (sum() ?? -n)
        let useRatio = !reset && energy > 0
        let p = useRatio ? Double(hundredths(.protein) ?? 0) * 4 / Double(energy) : 0.30
        let f = useRatio ? Double(hundredths(.fat) ?? 0) * 9 / Double(energy) : 0.25
        let proteinUnits = Int(Double(n) * p / 4)
        let fatUnits = Int(Double(n) * f / 36) * 4
        protein = Self.text(Double(proteinUnits) / 100)
        fat = Self.text(Double(fatUnits) / 100)
        carbs = Self.text(Double((n - 4*proteinUnits - 9*fatUnits) / 4) / 100)
        derived = nil
    }

    private var draft: Goals? {
        guard let cal = hundredths(.calories), cal > 0,
              let prot = hundredths(.protein), let fat = hundredths(.fat),
              let carb = hundredths(.carbs), prot + fat + carb > 0,
              let difference, difference >= 0, targetIssue == nil else { return nil }
        return Goals(cal: Double(cal)/100, prot: Double(prot)/100, fat: Double(fat)/100, carb: Double(carb)/100,
                     mode: mode, targetWeightKg: targetKg, weeklyChangeKg: mode == .maintain ? 0 : weekly)
    }

    var canSave: Bool { !saving && draft != nil }

    func save(to writer: any DashboardGoalsWriting) async -> Goals? {
        guard let draft, !saving else { return nil }
        saving = true
        issue = nil
        defer { saving = false }
        do { return try await writer.saveGoals(draft) }
        catch {
            issue = ConnectionRegion.inlineMessage(for: error)
            return nil
        }
    }
}

extension GoalsEditorModel {
    func manualEntry() {
        if calculated {
            calories = ""; protein = ""; fat = ""; carbs = ""
            derived = nil
            weekly = nil
            estimateUnavailable = false
        }
        calculated = false
        step = .editor
    }

    func fraction(_ field: Field) -> CGFloat {
        guard let n = hundredths(.calories), n > 0 else { return 0 }
        return min(1, CGFloat((hundredths(field) ?? 0) * field.factor) / CGFloat(n))
    }

    var warning: String? {
        if estimateUnavailable { return "Расчёт ниже 1 000 ккал. Автоматическую цель не предлагаем. Обсудите темп с врачом." }
        if let n = Int(calories), n > 0, n <= 1200 { return "Низкая калорийность. Обсудите план с врачом." }
        if pace?.band == 4 || (weekly ?? 0) < -1 { return "Зоны условны. Обсудите такой темп с врачом." }
        return nil
    }

    var status: String {
        if estimateUnavailable { return "Расчёт недоступен" }
        guard let difference else { return "Введите любые 3 значения из 4" }
        if difference < 0 { return "Сверх цели на \(Self.text(-difference)) ккал" }
        if let derived { return derived.title + " · авто" }
        if difference == 0 { return "БЖУ · \(calories) ккал" }
        return "Осталось \(Self.text(difference)) ккал"
    }
}
