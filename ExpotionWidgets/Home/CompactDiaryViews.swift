import SwiftUI
import WidgetKit

struct HomeSmallView: View {
    let entry: HomeEntry
    private var data: HomeData { entry.data }
    private var nutrition: NutritionSnapshot { entry.nutrition }
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let large = textSize >= .xxLarge
        VStack(alignment: .leading, spacing: large ? 2 : 5) {
            if entry.smallContent == .calories {
                calories
            } else {
                let isWeight = entry.smallContent == .weight
                let last = data.weights.compactMap { $0 }.last
                let amount = isWeight ? last.map { L("%@ кг", $0.formatted(.number.precision(.fractionLength(1)))) } ?? L("Нет замеров") : entry.mealTotal
                Text(isWeight ? L("Вес") : HomeEntry.names[entry.mealIndex])
                    .widgetFont(17, upTo: 21, weight: .semibold)
                Spacer(minLength: 0)
                Text(amount)
                    .widgetFont(24, upTo: 27, weight: .bold)
                    .monospacedDigit()
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                ViewThatFits(in: .horizontal) {
                    Label(L("Добавить"), systemImage: "plus").fixedSize()
                    Text(L("Добавить"))
                }
                .widgetFont(14, upTo: 19, weight: .semibold)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity).frame(height: large ? 40 : 34)
                .background(Color(red: 0, green: 0.66, blue: 0.29), in: Capsule())
                .accessibilityHidden(true)
            }
        }
        .padding(large ? 8 : 14)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityHint(entry.smallContent == .weight ? L("Добавить вес") : L("Добавить приём пищи"))
    }

    private var calories: some View {
        let progress = nutrition.calorieProgress
        return Group {
            GeometryReader { geo in
                let size = min(geo.size.width, geo.size.height)
                ZStack {
                    CalorieProgressRing(progress: progress, width: size * CalorieRing.homeStrokeRatio,
                                        track: .secondary.opacity(0.15),
                                        baseStyle: Color(red: 0, green: 0.71, blue: 0.32))
                    VStack(spacing: size * 0.012) {
                        Image(systemName: "plus")
                            .font(.system(size: size * 0.155, weight: .semibold))
                            .foregroundStyle(Color(red: 0, green: 0.68, blue: 0.31))
                        Text(diaryPercent(progress.ratio))
                            .font(.system(size: size * 0.225, weight: .bold))
                        WidgetLabel(L("%@ ккал", WidgetFormat.integer(nutrition.calories)), compact: WidgetFormat.integer(nutrition.calories))
                            .widgetFont(max(11, size * 0.092), upTo: 16, weight: .semibold)
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: size * 0.70)
                    .padding(.bottom, size * 0.034)
                    .monospacedDigit()
                    .minimumScaleFactor(0.65)
                }
                .frame(width: size, height: size)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("%@ от дневной цели, %@ из %@ ккал", diaryPercent(progress.ratio),
                                      WidgetFormat.integer(nutrition.calories), WidgetFormat.integer(nutrition.calorieGoal)))
            }
            Text(entry.calorieBalance)
                .widgetFont(12, upTo: 17, weight: .medium)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: .infinity)
                .minimumScaleFactor(0.85)
        }
    }
}

struct HomeMediumView: View {
    let entry: HomeEntry
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let large = textSize >= .xxLarge
        GeometryReader { geo in
            let scale = min(geo.size.width / 340, geo.size.height / 158)
            let button: CGFloat = large ? 44 : 38 * scale
            VStack(spacing: large ? 2 : 5) {
                HStack(spacing: large ? 5 : 7) {
                    Link(destination: HomeEntry.routes[entry.mealIndex].url) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(HomeEntry.names[entry.mealIndex]).widgetFont(16, upTo: 19, weight: .semibold)
                            Text(entry.mealTotal).widgetFont(12, upTo: 16).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    Spacer(minLength: 0)
                    if entry.data.features?.voice != false { WidgetAction(.voice, "mic", L("Голос")) }
                    if entry.data.features?.barcode != false { WidgetAction(.barcode, "barcode.viewfinder", L("Штрихкод")) }
                    Link(destination: HomeEntry.routes[entry.mealIndex].url) {
                        Image(systemName: "plus").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: button, height: button).background(.green, in: Circle())
                    }.accessibilityLabel(L("Добавить продукт"))
                }.frame(height: button)
                WidgetStats(nutrition: entry.nutrition, tall: entry.tall, scale: scale).frame(maxHeight: .infinity)
            }
            .padding(.horizontal, (large ? 10 : 16) * scale)
            .padding(.vertical, (large ? 6 : 11) * scale)
            .buttonStyle(.plain)
            .lineLimit(1)
        }
    }
}
