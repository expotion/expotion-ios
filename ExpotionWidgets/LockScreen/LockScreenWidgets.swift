import SwiftUI
import WidgetKit

struct NutritionSummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "expotion.lock.nutrition", provider: NutritionTimeline()) { entry in
            NutritionCard(nutrition: entry.nutrition, compact: true)
                .padding(.horizontal, 2)
                .containerBackground(for: .widget) { Color.clear }
                .widgetURL(NutritionShortcut.diary.url)
        }
        .configurationDisplayName("Сводка КБЖУ")
        .description("Показывает калории, белки, жиры и углеводы за день.")
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

struct AddMealWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "expotion.lock.addMeal", provider: NutritionTimeline()) { _ in
            CircularShortcut(symbol: "plus", title: "Добавить приём", action: .meal)
        }
        .configurationDisplayName("Добавить приём")
        .description("Открывает добавление приёма пищи.")
        .supportedFamilies([.accessoryCircular])
        .contentMarginsDisabled()
    }
}

struct BarcodeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "expotion.lock.barcode", provider: NutritionTimeline()) { entry in
            if entry.nutrition.features?.barcode == false {
                CircularShortcut(symbol: "magnifyingglass", title: "Поиск продукта", action: .meal)
            } else {
                CircularShortcut(symbol: "barcode.viewfinder", title: "Сканер штрихкода", action: .barcode)
            }
        }
        .configurationDisplayName("Сканер штрихкода")
        .description("Открывает камеру для сканирования штрихкода продукта.")
        .supportedFamilies([.accessoryCircular])
        .contentMarginsDisabled()
    }
}

private struct CircularShortcut: View {
    let symbol: String
    let title: String
    let action: NutritionShortcut

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .semibold))
        }
        .accessibilityLabel(title)
        .containerBackground(for: .widget) { Color.clear }
        .widgetURL(action.url)
    }
}

struct RoutineWidget: Widget {
    nonisolated static let kind = "expotion.lock.routine"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: NutritionTimeline()) { entry in
            if entry.nutrition.features?.routine == false {
                NutritionCard(nutrition: entry.nutrition, compact: true)
                    .containerBackground(for: .widget) { Color.clear }
                    .widgetURL(NutritionShortcut.diary.url)
            } else {
                RoutineGoalList(titles: entry.nutrition.upcomingRoutines ?? [], compact: true)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .containerBackground(for: .widget) { Color.clear }
                    .widgetURL(NutritionShortcut.routine.url)
            }
        }
        .configurationDisplayName("Цели рутины")
        .description("Показывает до трёх ближайших незакрытых целей и открывает рутину.")
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

struct CalorieRingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "expotion.lock.calories", provider: NutritionTimeline()) { entry in
            CalorieRing(nutrition: entry.nutrition, compact: true)
                .padding(2)
                .containerBackground(for: .widget) { Color.clear }
                .widgetURL(NutritionShortcut.diary.url)
        }
        .configurationDisplayName("Кольцо калорий")
        .description("Калории и процент дневной цели.")
        .supportedFamilies([.accessoryCircular])
        .contentMarginsDisabled()
    }
}
