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
            case .calories: L("Калории")
            case .protein: L("Белки")
            case .fat: L("Жиры")
            case .carbs: L("Углеводы")
            }
        }
    }

    var step: Step
    var calories: String
    var protein: String
    var fat: String
    var carbs: String
    var target: String { didSet { editRevision += 1 } }
    var mode: NutritionGoalMode
    var params = GoalEstimate()
    var derived: Field?
    private var lastEdit: Field?
    private var customProtein = false
    private var customMacros = false
    private var parametersOrigin: Step = .editor
    private var previousParams: GoalEstimate?
    private var manualDraft: (values: [String], mode: NutritionGoalMode, derived: Field?, custom: Bool, customProtein: Bool)?
    private(set) var editRevision = 0
    var maintenance: Int? { params.maintenance }
    var hasPace: Bool { step == .editor && params.kg != nil && (10...99).contains(Int(params.age) ?? 0) }

    // Restoring the calculator must never reset a manually edited calorie or macro target.
    func restorePace() {
        guard hasPace else { return }
        if let weekly, weekly.isFinite {
            setRate(weekly)
        } else {
            syncRateToCalories()
        }
    }
    var calculated = false
    var issue: String?
    var estimateUnavailable = false
    private(set) var saving = false
    private var weekly: Double?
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
        if field == .calories || derived == .calories { syncRateToCalories() }
    }

    private func syncRateToCalories() {
        guard hasPace, !params.growing, let base = maintenance,
              let n = Int(calories), (1...99999).contains(n) else { return }
        let delta = Double(n - base) / GoalEstimate.dailyPerWeeklyKg
        setRate((delta * 100).rounded() / 100)
    }

    var difference: Double? { sum().map { Double(-$0) / 100 } }
    var targetKg: Double? { DiaryDay.number(target) }
    var targetIssue: String? {
        if target.isEmpty { return nil }
        guard let t = targetKg, (30...300).contains(t), abs(t*100 - (t*100).rounded()) < 1e-7 else {
            return L("Укажите вес от 30 до 300 кг с точностью до сотых.")
        }
        if hasPace, let w = params.kg {
            if mode == .gain && t <= w { return L("Для набора укажите вес выше текущего.") }
            if mode == .lose && t >= w { return L("Для снижения укажите вес ниже текущего.") }
            if mode == .maintain && t != w { return L("Для изменения веса выберите набор или похудение.") }
        }
        return nil
    }

    var pace: GoalEstimate.Pace? {
        guard hasPace, let w = params.kg else { return nil }
        return .init(kg: w, weekly: weekly ?? 0, gain: mode == .gain)
    }
    var savedRate: Double? { weekly }

    private func setRate(_ rate: Double) {
        weekly = rate
        mode = rate == 0 ? .maintain : (rate < 0 ? .lose : .gain)
    }

    private func preset(_ choice: NutritionGoalMode, kg: Double) -> Double {
        GoalEstimate.Pace.rate(at: choice == .maintain ? 0.5 : (choice == .gain ? 0.625 : 0.375), kg: kg)
    }

    func selectMode(_ new: NutritionGoalMode) {
        guard hasPace, let kg = params.kg else {
            if mode != new { weekly = nil }
            mode = new
            return
        }
        updatePlan(preset(new, kg: kg))
    }

    func moveSlider(to position: Double) {
        guard let pace else { return }
        updatePlan(GoalEstimate.Pace.rate(at: position, kg: pace.kg))
    }

    private func updatePlan(_ rate: Double) {
        editRevision += 1
        setRate(rate)
        if !params.growing, let base = maintenance { applyRate(base: base, reset: false) }
    }

    func calculate(rate: Double? = nil) {
        guard let base = params.maintenance, let w = params.kg else { return }
        previousParams = nil
        customProtein = false
        customMacros = false
        calculated = true
        if params.growing { target = "" }
        let previous = weekly.flatMap { value -> Double? in
            guard value.isFinite, mode == .gain ? value > 0 : value < 0 else { return nil }
            return value
        }
        let chosen = rate.map { mode == .gain ? $0 : -$0 }
        setRate(mode == .maintain ? 0 : chosen ?? previous ?? preset(mode, kg: w))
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
            return L("Для %@ г белка нужно минимум %lld ккал.", amount, (floor * 4 + 99) / 100)
        }
        if let p = hundredths(.protein), p < floor { return L("Белок ниже 0,6 г/кг. При вашем весе это %@ г.", amount) }
        return nil
    }

    func weightDidChange() {
        editRevision += 1
    }

    func openParameters() {
        if hasPace, !onboarding {
            settleEdits()
            previousParams = params
        } else if !calculated {
            settleEdits()
            parametersOrigin = step
            manualDraft = (Field.allCases.map { self[$0] }, mode, derived, customMacros, customProtein)
        }
        step = .parameters
    }

    func leaveParameters() {
        if let previousParams {
            params = previousParams
            self.previousParams = nil
            step = .editor
            return
        }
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
        restorePace()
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
        let savedTarget = hasPace ? targetKg : (keepPlan ? initial.targetWeightKg : nil)
        let savedWeekly = hasPace ? weekly : (keepPlan ? initial.weeklyChangeKg : nil)
        return Goals(cal: Double(cal)/100, prot: Double(prot)/100, fat: Double(fat)/100, carb: Double(carb)/100,
                     mode: mode, targetWeightKg: savedTarget,
                     weeklyChangeKg: mode == .maintain && (hasPace || !keepPlan) ? 0 : savedWeekly)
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
                issue = L("Укажите калории или заполните БЖУ.")
                return nil
            }
            calories = String((energy + 99) / 100)
        }
        if hundredths(.calories) == 0 { calories = "1" }
        if willBalance { balance() }
        guard let draft else {
            issue = L("Проверьте числа в полях КБЖУ.")
            return nil
        }
        if hasPace, !target.isEmpty, targetKg.map({ (30...300).contains($0) }) != true {
            issue = L("Укажите вес от 30 до 300 кг или оставьте поле пустым.")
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
            return L("Крайне низкая калорийность. Такой рацион может быть опасен. Обсудите план с врачом.")
        }
        if let n = Int(calories), n > 0, n <= 1200 { return L("Низкая калорийность. Обсудите план с врачом.") }
        if hundredths(.fat) == 0 { return L("Организму необходимы жиры. Проверьте цель по жирам.") }
        if hasPace, !params.growing, pace?.band == 4 || (weekly ?? 0) < -1 { return L("Зоны условны. Обсудите такой темп с врачом.") }
        return nil
    }

}
