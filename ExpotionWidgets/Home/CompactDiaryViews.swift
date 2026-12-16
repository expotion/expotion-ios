import SwiftUI
import WidgetKit

struct HomeSmallView: View {
    let entry: HomeEntry
    private var data: HomeData { entry.data }
    private var nutrition: NutritionSnapshot { entry.nutrition }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if entry.smallContent == .calories {
                GeometryReader { geo in
                    let size = min(geo.size.width, geo.size.height)
                    let progress = nutrition.calorieProgress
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
                            Text(L("%@ ккал", WidgetFormat.integer(nutrition.calories)))
                                .font(.system(size: size * 0.092, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: size * 0.63)
                        .lineLimit(1)
                        .padding(.bottom, size * 0.034)
                        .monospacedDigit()
                        .minimumScaleFactor(0.55)
                    }
                    .frame(width: size, height: size)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(L("Добавить приём пищи"))
                }
                Text(entry.calorieBalance)
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            } else {
                let isWeight = entry.smallContent == .weight
                Text(isWeight ? L("Вес") : HomeEntry.names[entry.mealIndex]).font(.system(size: 17, weight: .semibold))
                Spacer(minLength: 0)
                let last = data.weights.compactMap { $0 }.last
                Text(isWeight ? last.map { L("%@ кг", $0.formatted(.number.precision(.fractionLength(1)))) } ?? L("Нет замеров") : entry.mealTotal)
                    .font(.system(size: 24, weight: .bold)).monospacedDigit()
                Spacer(minLength: 0)
                Label(L("Добавить"), systemImage: "plus")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 34)
                    .background(Color(red: 0, green: 0.66, blue: 0.29), in: Capsule())
            }
        }.padding(14).lineLimit(1).minimumScaleFactor(0.65)
    }
}

struct HomeMediumView: View {
    let entry: HomeEntry

    var body: some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / 340, geo.size.height / 158)
            VStack(spacing: 5) {
                HStack(spacing: 7) {
                    Link(destination: HomeEntry.routes[entry.mealIndex].url) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(HomeEntry.names[entry.mealIndex]).font(.system(size: 16, weight: .semibold))
                            Text(entry.mealTotal).font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if entry.data.features?.voice != false { WidgetAction(.voice, "mic", L("Голос")) }
                    if entry.data.features?.barcode != false { WidgetAction(.barcode, "barcode.viewfinder", L("Штрихкод")) }
                    Link(destination: HomeEntry.routes[entry.mealIndex].url) {
                        Image(systemName: "plus").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 38 * scale, height: 38 * scale).background(.green, in: Circle())
                    }.accessibilityLabel(L("Добавить продукт"))
                }.frame(height: 38 * scale)
                WidgetStats(nutrition: entry.nutrition, tall: entry.tall, scale: scale).frame(maxHeight: .infinity)
            }.padding(.horizontal, 16 * scale).padding(.vertical, 11 * scale)
                .buttonStyle(.plain).lineLimit(1).minimumScaleFactor(0.75)
        }
    }
}
