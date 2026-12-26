import SwiftUI

struct CalorieRing: View {
    let nutrition: NutritionSnapshot
    let compact: Bool

    var lineWidth: CGFloat? = nil
    static let homeStrokeRatio: CGFloat = 0.09
    private var strokeWidth: CGFloat { lineWidth ?? (compact ? 3 : 5) }

    var body: some View {
        let progress = nutrition.calorieProgress
        ZStack {
            CalorieProgressRing(
                progress: progress,
                width: strokeWidth,
                track: .primary.opacity(0.16),
                baseStyle: compact ? Color.primary.opacity(progress.widgetOpacity(compact: compact)) : .green
            )
            VStack(spacing: compact ? 1 : 2) {
                Text(diaryPercent(progress.ratio))
                    .widgetFont(compact ? 11 : 21, upTo: compact ? 13 : 25, weight: .semibold)
                Text(WidgetFormat.integer(nutrition.calories))
                    .widgetFont(compact ? 9 : 14, upTo: compact ? 12 : 18, weight: .medium)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, compact ? 6 : 10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Калории"))
        .accessibilityValue(
            L("%@ от дневной цели, %@ из %@ ккал", diaryPercent(progress.ratio), WidgetFormat.integer(nutrition.calories), WidgetFormat.integer(nutrition.calorieGoal))
        )
    }
}

private struct MacroBar: View {
    let name: String
    let value: Double
    let goal: Double
    let mode: NutritionGoalMode
    let color: Color
    let style: WidgetMacros.Style

    private var compact: Bool { style == .lockScreen }

    var body: some View {
        let progress = NutritionProgress(value: value, goal: goal, mode: mode)
        let actual = WidgetFormat.integer(value)
        let target = WidgetFormat.integer(goal)
        let abbreviation = String(name.prefix(1))
        VStack(spacing: style == .activity ? 3 : 1) {
            ViewThatFits(in: .horizontal) {
                if style == .home {
                    reading(name, "\(actual) / \(target)")
                }
                reading(abbreviation, "\(actual) / \(target)")
                reading(abbreviation, "\(actual)/\(target)")
                reading(abbreviation, actual).minimumScaleFactor(0.75)
            }
            .widgetFont(compact ? 9 : 12, upTo: compact ? 12 : (style == .home ? 17 : 21))
            .lineLimit(1)
            NutritionProgressBar(
                progress: progress,
                color: color.opacity(progress.widgetOpacity(compact: compact)),
                track: .primary.opacity(0.14),
                height: compact ? 2 : (style == .home ? 3 : 4)
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(L("%@ из %@ г", actual, target))
    }

    private func reading(_ title: String, _ amount: String) -> some View {
        HStack(spacing: 0) {
            Text(title).fontWeight(.semibold).fixedSize()
            Spacer(minLength: 3)
            Text(amount).monospacedDigit()
        }
    }
}

private extension NutritionProgress {
    func widgetOpacity(compact: Bool) -> Double {
        compact && mode != .gain && overflow > 0 ? 0.55 : 1
    }
}

struct WidgetMacros: View {
    enum Style { case home, activity, lockScreen }
    let nutrition: NutritionSnapshot
    let style: Style
    let spacing: CGFloat

    var body: some View {
        VStack(spacing: spacing) {
            bar(L("Белки"), nutrition.protein, nutrition.proteinGoal, style == .home ? .green : .blue)
            bar(L("Жиры"), nutrition.fat, nutrition.fatGoal, .orange)
            bar(L("Углеводы"), nutrition.carbs, nutrition.carbGoal, .purple)
        }
    }

    private func bar(_ name: String, _ amount: Double, _ goal: Double, _ color: Color) -> some View {
        MacroBar(name: name, value: amount, goal: goal, mode: nutrition.goalMode,
                 color: style == .lockScreen ? .primary : color, style: style)
    }
}
