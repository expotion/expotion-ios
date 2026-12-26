import ExpotionDesign
import SwiftUI

struct DiarySummaryView: View {
    let entries: [Entry]
    let goals: Goals
    let editGoals: () -> Void
    @Environment(\.expUsesLargeLayout) private var large

    var body: some View {
        let calories = total(\.caloriesPer100g)
        let progress = NutritionProgress(value: calories, goal: goals.cal, mode: goals.goalMode)
        VStack(alignment: .leading, spacing: 18) {
            // The ring must not move to a new row when the calorie digits change.
            if large {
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
            if large {
                VStack(alignment: .leading, spacing: 12) { macros }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 10) { macros }
                    VStack(alignment: .leading, spacing: 12) { macros }
                }
            }
            if entries.contains(where: { $0.product.hasInvalidDiaryNutrition }) {
                Text(L("Некорректные значения КБЖУ исключены из итогов"))
                    .expFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .expCard(padding: ExpCalcStyle.diaryCardContentInset)
    }

    @ViewBuilder private func calorieTotal(_ calories: Double) -> some View {
        let target = L("Цель: %@ ккал", format(goals.cal, 0))
        let value = format(calories, 0)
        VStack(alignment: .leading, spacing: 4) {
            Button(action: editGoals) {
                Label(target, fixedSymbol: "pencil", size: 14)
                    .expFont(.caption, weight: .medium)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, large ? 12 : 10)
                    .padding(.vertical, large ? 8 : 5)
                    .frame(minHeight: large ? ExpCalcStyle.minimumTapSize : ExpCalcStyle.dayControlSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: ExpCalcStyle.mediumCardRadius))
            .accessibilityLabel(target)
            .accessibilityHint(L("Изменить калории"))
            .accessibilityIdentifier("diary.calorieGoal")
            ViewThatFits(in: .horizontal) {
                Text(value).expFont(.calorieTotal, weight: .semibold).tracking(-1.5).fixedSize()
                Text(value).expFont(.largeTitle, weight: .semibold).fixedSize()
                Text(value).expFont(.title2, weight: .semibold).fixedSize(horizontal: false, vertical: true)
            }
            .monospacedDigit()
            .accessibilityValue(L("ккал"))
            Text(L("из %@ · осталось %@", format(goals.cal, 0), format(max(0, goals.cal - calories), 0)))
                .expFont(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func ring(_ progress: NutritionProgress) -> some View {
        let circle = CalorieProgressRing(
            progress: progress,
            width: large ? 8 : 11,
            track: .primary.opacity(0.08),
            baseStyle: ExpCalcStyle.greenGradient
        )
        let value = Text(diaryPercent(progress.ratio)).expFont(.headline).monospacedDigit()
        Group {
            if large {
                // Put the percentage outside the circle so the type can grow independently.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        circle.frame(width: 68, height: 68)
                        value.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        circle.frame(width: 68, height: 68)
                        value.fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                ZStack {
                    circle
                    value.lineLimit(1).minimumScaleFactor(0.55).padding(.horizontal, 14)
                }
                .frame(width: 110, height: 110)
            }
        }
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

    @ViewBuilder private func macro(_ name: String, icon: String, _ value: Double, _ goal: Double, _ color: Color) -> some View {
        let amount = format(value, 1)
        let target = format(goal, 0)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
                Text(name).expFont(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(amount)
                    .expFont(.title3, weight: .semibold)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                Text(L("г")).expFont(.caption).foregroundStyle(.secondary).fixedSize()
            }
            NutritionProgressBar(
                progress: NutritionProgress(value: value, goal: goal, mode: goals.goalMode),
                color: color, track: Color.primary.opacity(0.06), height: 6.8
            )
            Text(L("из %@ г", target)).expFont(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(L("%@ из %@ г", amount, target))
    }

    private func total(_ field: KeyPath<Product, Double?>) -> Double {
        entries.reduce(0) { $0 + ($1.product.diaryNutrient(field, grams: $1.grams) ?? 0) }
    }

    private func format(_ value: Double, _ digits: Int) -> String {
        diaryNumber(value, digits: digits...digits)
    }
}
