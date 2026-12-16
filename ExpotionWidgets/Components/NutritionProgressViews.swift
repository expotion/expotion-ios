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
            VStack(spacing: compact ? 1 : 3) {
                Text(diaryPercent(progress.ratio))
                    .font(.system(size: compact ? 11 : 21, weight: .semibold))
                Text(WidgetFormat.integer(nutrition.calories))
                    .font(.system(size: compact ? 9 : 14, weight: .medium))
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .padding(.horizontal, compact ? 7 : 13)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Калории"))
        .accessibilityValue(
            L("%@ от дневной цели, %@ из %@ ккал", diaryPercent(progress.ratio), WidgetFormat.integer(nutrition.calories), WidgetFormat.integer(nutrition.calorieGoal))
        )
    }
}

private struct MacroBar: View {
    let label: String
    let name: String
    let value: Double
    let goal: Double
    let mode: NutritionGoalMode
    let color: Color
    let compact: Bool

    var body: some View {
        let progress = NutritionProgress(value: value, goal: goal, mode: mode)
        VStack(spacing: compact ? 1 : 3) {
            HStack(spacing: 2) {
                Text(label)
                    .fontWeight(.semibold)
                Spacer(minLength: 2)
                Text("\(WidgetFormat.integer(value)) / \(WidgetFormat.integer(goal))")
                    .monospacedDigit()
            }
            .font(.system(size: compact ? 9 : 12))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            NutritionProgressBar(
                progress: progress,
                color: color.opacity(progress.widgetOpacity(compact: compact)),
                track: .primary.opacity(0.14),
                height: compact ? 2 : 4
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(L("%@ из %@ г", WidgetFormat.integer(value), WidgetFormat.integer(goal)))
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
        let compact = style == .lockScreen
        return MacroBar(label: style == .home ? name : String(name.prefix(1)), name: name,
                        value: amount, goal: goal, mode: nutrition.goalMode,
                        color: compact ? .primary : color, compact: compact)
    }
}
