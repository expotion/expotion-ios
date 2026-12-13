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
    private var lastEdit: Field?
    private var customProtein = false
    private var customMacros = false
    private var parametersOrigin: Step = .editor
    private var manualDraft: (values: [String], mode: NutritionGoalMode, derived: Field?, custom: Bool, customProtein: Bool)?
    private(set) var editRevision = 0
    private var originalBase: Int? {
        guard !onboarding, let rate = initial.weeklyChangeKg, rate.isFinite else { return nil }
        let base = initial.cal - rate * GoalEstimate.dailyPerWeeklyKg
        return (1...99999).contains(base) ? Int(base.rounded()) : nil
    }
    var maintenance: Int? { params.maintenance ?? originalBase }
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
        // Older targets can disagree with their calorie budget. Resolve this
        // before the first frame, keeping protein and fat when they fit.
        if !onboarding, willBalance, let result = allocation(keeping: .protein) {
            apply(result)
        }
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
        lastEdit = field
        editRevision += 1
        if field != .calories { customMacros = true }
        if let derived, derived != field { self[derived] = "" }
        derived = nil
        if field == .protein { customProtein = true }
        self[field] = field == .calories && Int(value) == 0 ? "1" : value
        let missing = Field.allCases.filter { self[$0].isEmpty }
        if missing.count == 1, let empty = missing.first, empty != field,
           let total = sum(excluding: empty), -total * empty.factor >= 0 {
            derived = empty
            self[empty] = empty == .calories ? String(max(1, (total + 99) / 100))
                : Self.text(Double(-total / empty.factor) / 100)
        }
        estimateUnavailable = false
        if calculated, !params.growing, field == .calories || derived == .calories, let base = maintenance, let n = Int(calories), (1...99999).contains(n), mode != .maintain {
            // The slider bounds only constrain dragging, not a typed calorie target.
            let change = (Double(n - base) * 100 / GoalEstimate.dailyPerWeeklyKg).rounded() / 100
            weekly = (mode == .gain ? change >= 0 : change <= 0) ? change : nil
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
        if calculated {
            if params.growing { weekly = 0 }
            else { calculate() }
        }
    }

    func adjustRate(_ rate: Double) {
        guard let pace else { return }
        let value = (min(pace.maximum, rate) * 100).rounded() / 100
        weekly = mode == .gain ? value : -value
        if params.growing { return }
        if mode == .gain { lastGain = value } else { lastLoss = value }
        guard let base = maintenance else { return }
        applyRate(base: base, reset: false)
    }

    func calculate(rate: Double? = nil) {
        guard let base = params.maintenance, let w = params.kg else { return }
        customProtein = false
        customMacros = false
        calculated = true
        if params.growing {
            target = ""
            weekly = mode == initial.goalMode ? (initial.weeklyChangeKg ?? 0) : 0
            applyRate(base: base, reset: true)
            return
        }
        let gain = mode == .gain
        let cap = GoalEstimate.Pace(kg: w, weekly: 0, gain: gain).maximum
        let value = (min(cap, rate ?? (gain ? lastGain : lastLoss)) * 100).rounded() / 100
        if gain { lastGain = value } else if mode == .lose { lastLoss = value }
        weekly = mode == .maintain ? 0 : (gain ? value : -value)
        applyRate(base: base, reset: true)
    }

    private func applyRate(base: Int, reset: Bool) {
        lastEdit = nil
        let n = params.growing ? base : base + Int(((weekly ?? 0) * GoalEstimate.dailyPerWeeklyKg).rounded())
        estimateUnavailable = n < 1000
        derived = nil
        calories = String(max(1, n))
        balance(reset: reset)
        step = .editor
    }

    var minimumProtein: Int? {
        guard let kg = params.kg else { return nil }
        return Int(ceil(kg * 60 - 1e-8))
    }

    var proteinMessage: String? {
        guard let floor = minimumProtein else { return nil }
        let amount = Self.text(Double(floor) / 100)
        if let n = hundredths(.calories), n < floor * 4 {
            return "Для \(amount) г белка нужно минимум \((floor * 4 + 99) / 100) ккал."
        }
        if let p = hundredths(.protein), p < floor { return "Белок ниже 0,6 г/кг. При вашем весе это \(amount) г." }
        return nil
    }

    func weightDidChange() {
        editRevision += 1
    }

    func openParameters() {
        if !calculated {
            settleEdits()
            parametersOrigin = step
            manualDraft = (Field.allCases.map { self[$0] }, mode, derived, customMacros, customProtein)
        }
        step = .parameters
    }

    func leaveParameters() {
        if let draft = manualDraft {
            for (field, value) in zip(Field.allCases, draft.values) { self[field] = value }
            mode = draft.mode
            derived = draft.derived
            customMacros = draft.custom
            customProtein = draft.customProtein
        }
        manualDraft = nil
        lastEdit = nil
        calculated = false
        estimateUnavailable = false
        weekly = initial.weeklyChangeKg
        target = initial.targetWeightKg.map(Self.text) ?? ""
        step = parametersOrigin
    }

    private func allocation(keeping: Field?, reset: Bool = false) -> MacroAllocation? {
        guard let budget = hundredths(.calories), budget > 0 else { return nil }
        let suggested = customProtein ? 0 : (minimumProtein ?? 0)
        let floor = suggested * 4 <= budget ? suggested : 0
        return MacroAllocation(budget: budget, minimum: floor,
                               p: hundredths(.protein) ?? 0, f: hundredths(.fat) ?? 0,
                               c: hundredths(.carbs) ?? 0, keeping: keeping,
                               weight: reset || !customMacros ? params.kg : nil)
    }

    func balance(reset: Bool = false) {
        guard let result = allocation(keeping: reset ? nil : lastEdit, reset: reset) else { return }
        apply(result)
    }

    private func apply(_ result: MacroAllocation) {
        protein = Self.text(Double(result.protein) / 100)
        fat = Self.text(Double(result.fat) / 100)
        carbs = Self.text(Double(result.carbs) / 100)
        lastEdit = nil
        derived = nil
    }

    func settleEdits() {
        guard step == .editor, !saving, derived != .calories, willBalance else { return }
        balance()
    }

    private var draft: Goals? {
        guard difference == 0, let input = hundredths(.calories),
              let prot = protein.isEmpty ? 0 : hundredths(.protein),
              let fat = fat.isEmpty ? 0 : hundredths(.fat),
              let carb = carbs.isEmpty ? 0 : hundredths(.carbs) else { return nil }
        let cal = max(100, input)
        let keepPlan = mode == initial.goalMode
        let savedTarget = calculated ? targetKg : (keepPlan ? initial.targetWeightKg : nil)
        let savedWeekly = calculated ? weekly : (keepPlan ? initial.weeklyChangeKg : nil)
        return Goals(cal: Double(cal)/100, prot: Double(prot)/100, fat: Double(fat)/100, carb: Double(carb)/100,
                     mode: mode, targetWeightKg: savedTarget,
                     weeklyChangeKg: mode == .maintain && (calculated || !keepPlan) ? 0 : savedWeekly)
    }

    var willBalance: Bool {
        guard let budget = hundredths(.calories), budget > 0, difference != 0 else { return false }
        return [Field.protein, .fat, .carbs].allSatisfy { self[$0].isEmpty || hundredths($0) != nil }
    }

    var canSave: Bool { !saving }

    func save(to writer: any DashboardGoalsWriting) async -> Goals? {
        guard canSave else { return nil }
        if calories.isEmpty {
            guard let energy = sum(excluding: .calories), energy > 0 else {
                issue = "Укажите калории или заполните БЖУ."
                return nil
            }
            calories = String((energy + 99) / 100)
        }
        if hundredths(.calories) == 0 { calories = "1" }
        if willBalance { balance() }
        guard let draft else {
            issue = "Проверьте числа в полях КБЖУ."
            return nil
        }
        if calculated, !target.isEmpty, targetKg.map({ (30...300).contains($0) }) != true {
            issue = "Укажите вес от 30 до 300 кг или оставьте поле пустым."
            return nil
        }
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
        customProtein = false
        customMacros = false
        lastEdit = nil
        calculated = false
        step = .editor
    }

    func fraction(_ field: Field) -> CGFloat {
        guard let n = hundredths(.calories), n > 0 else { return 0 }
        return min(1, CGFloat((hundredths(field) ?? 0) * field.factor) / CGFloat(n))
    }

    var warning: String? {
        if estimateUnavailable || (Int(calories) ?? 1000) < 1000 {
            return "Крайне низкая калорийность. Такой рацион может быть опасен. Обсудите план с врачом."
        }
        if let n = Int(calories), n > 0, n <= 1200 { return "Низкая калорийность. Обсудите план с врачом." }
        if hundredths(.fat) == 0 { return "Организму необходимы жиры. Проверьте цель по жирам." }
        if calculated, !params.growing, pace?.band == 4 || (weekly ?? 0) < -1 { return "Зоны условны. Обсудите такой темп с врачом." }
        return nil
    }

}
