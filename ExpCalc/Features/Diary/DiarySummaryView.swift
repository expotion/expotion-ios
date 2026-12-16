import ExpotionDesign
import SwiftUI

struct DiarySummaryView: View {
    let entries: [Entry]
    let goals: Goals
    let editGoals: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let calories = total(\.caloriesPer100g)
        let progress = NutritionProgress(value: calories, goal: goals.cal, mode: goals.goalMode)
        VStack(alignment: .leading, spacing: 18) {
            // The ring must not move to a new row when the calorie digits change.
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    calorieTotal(calories)
                    ring(progress)
                }
            } else {
                HStack(alignment: .center, spacing: 10) {
                    calorieTotal(calories)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ring(progress)
                }
            }
            Divider()
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) { macros }
            } else {
                HStack(alignment: .top, spacing: 10) { macros }
            }
            if entries.contains(where: { $0.product.hasInvalidDiaryNutrition }) {
                Text(L("Некорректные значения КБЖУ исключены из итогов"))
                    .expFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .expCard(padding: ExpCalcStyle.diaryCardContentInset)
    }

    private func calorieTotal(_ calories: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(action: editGoals) {
                Label(L("Цель: %@ ккал", format(goals.cal, 0)), fixedSymbol: "pencil", size: 14)
                    .expFont(.caption, weight: .medium)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    .minimumScaleFactor(0.75)
            }
            .buttonStyle(.glass)
            .tint(.primary)
            .accessibilityIdentifier("diary.calorieGoal")
            Text(format(calories, 0)).expFont(.calorieTotal, weight: .semibold)
                .monospacedDigit().tracking(-1.5).lineLimit(1).minimumScaleFactor(0.55)
            Text(L("из %@ · осталось %@", format(goals.cal, 0), format(max(0, goals.cal - calories), 0)))
                .expFont(.footnote).foregroundStyle(.secondary)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(0.75)
        }
    }

    private func ring(_ progress: NutritionProgress) -> some View {
        ZStack {
            CalorieProgressRing(
                progress: progress,
                width: 11,
                track: .primary.opacity(0.08),
                baseStyle: ExpCalcStyle.greenGradient
            )
            Text(diaryPercent(progress.ratio))
                .expFont(.headline).monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .padding(.horizontal, 14)
        }
        .frame(width: 110, height: 110)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Дневная цель по калориям"))
        .accessibilityIdentifier("diary.calorieRing")
        .accessibilityValue(diaryPercent(progress.ratio))
    }

    @ViewBuilder private var macros: some View {
        macro(L("Белки"), icon: "MacroProtein", total(\.proteinPer100g), goals.prot, ExpCalcStyle.green)
        macro(L("Жиры"), icon: "MacroFat", total(\.fatPer100g), goals.fat, ExpCalcStyle.orange)
        macro(L("Углеводы"), icon: "MacroCarbs", total(\.carbsPer100g), goals.carb, ExpCalcStyle.purple)
    }

    private func macro(_ name: String, icon: String, _ value: Double, _ goal: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
                Text(name).expFont(.caption).foregroundStyle(.secondary)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    .minimumScaleFactor(0.75)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(format(value, 1))
                    .expFont(.title3, weight: .semibold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(L("г")).expFont(.caption).foregroundStyle(.secondary)
            }
            NutritionProgressBar(
                progress: NutritionProgress(value: value, goal: goal, mode: goals.goalMode),
                color: color, track: Color.primary.opacity(0.06), height: 6.8
            )
            Text(L("из %@ г", format(goal, 0))).expFont(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func total(_ field: KeyPath<Product, Double?>) -> Double {
        entries.reduce(0) { $0 + ($1.product.diaryNutrient(field, grams: $1.grams) ?? 0) }
    }

    private func format(_ value: Double, _ digits: Int) -> String {
        diaryNumber(value, digits: digits...digits)
    }
}
