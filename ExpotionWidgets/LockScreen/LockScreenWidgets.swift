import SwiftUI
import WidgetKit

struct NutritionSummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "expotion.lock.nutrition", provider: NutritionTimeline()) { entry in
            entry.content {
                NutritionCard(nutrition: entry.nutrition, compact: true)
                    .padding(.horizontal, 2)
                    .containerBackground(for: .widget) { Color.clear }
                    .widgetURL(NutritionShortcut.diary.url)
            }
        }
        .configurationDisplayName(L("Сводка КБЖУ"))
        .description(L("Показывает калории, белки, жиры и углеводы за день."))
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

struct AddMealWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "expotion.lock.addMeal", provider: NutritionTimeline()) { entry in
            entry.content {
                CircularShortcut(symbol: "plus", title: L("Добавить приём"), action: .meal)
            }
        }
        .configurationDisplayName(L("Добавить приём"))
        .description(L("Открывает добавление приёма пищи."))
        .supportedFamilies([.accessoryCircular])
        .contentMarginsDisabled()
    }
}

struct BarcodeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "expotion.lock.barcode", provider: NutritionTimeline()) { entry in
            entry.content {
                if entry.nutrition.features?.barcode == false {
                    CircularShortcut(symbol: "magnifyingglass", title: L("Поиск продукта"), action: .meal)
                } else {
                    CircularShortcut(symbol: "barcode.viewfinder", title: L("Сканер штрихкода"), action: .barcode)
                }
            }
        }
        .configurationDisplayName(L("Сканер штрихкода"))
        .description(L("Открывает камеру для сканирования штрихкода продукта."))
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
            entry.content {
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
        }
        .configurationDisplayName(L("Цели рутины"))
        .description(L("Показывает до трёх ближайших незакрытых целей и открывает рутину."))
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

struct CalorieRingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "expotion.lock.calories", provider: NutritionTimeline()) { entry in
            entry.content {
                CalorieRing(nutrition: entry.nutrition, compact: true)
                    .padding(2)
                    .containerBackground(for: .widget) { Color.clear }
                    .widgetURL(NutritionShortcut.diary.url)
            }
        }
        .configurationDisplayName(L("Кольцо калорий"))
        .description(L("Калории и процент дневной цели."))
        .supportedFamilies([.accessoryCircular])
        .contentMarginsDisabled()
    }
}

private extension NutritionEntry {
    @MainActor @ViewBuilder
    func content<Content: View>(@ViewBuilder make: () -> Content) -> some View {
        if widgetsEnabled {
            make()
        } else {
            DisabledWidgetView()
                .containerBackground(for: .widget) { Color.clear }
        }
    }
}
