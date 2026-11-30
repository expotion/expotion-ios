import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ExpotionWidgets: WidgetBundle {
    var body: some Widget {
        NutritionSummaryWidget()
        AddMealWidget()
        CalorieRingWidget()
        NutritionLiveActivity()
    }
}

private struct NutritionEntry: TimelineEntry {
    let date: Date
    let nutrition: NutritionSnapshot
}

private struct NutritionTimeline: TimelineProvider {
    func placeholder(in context: Context) -> NutritionEntry {
        NutritionEntry(date: .now, nutrition: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (NutritionEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry(at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NutritionEntry>) -> Void) {
        let now = Date.now
        let nextDay = Calendar.current.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(3_600)
        completion(Timeline(entries: [entry(at: now), entry(at: nextDay)], policy: .after(nextDay)))
    }

    private func entry(at time: Date) -> NutritionEntry {
        let today = NutritionSurfaceStore.load().flatMap {
            Calendar.current.isDate($0.day, inSameDayAs: time) ? $0 : nil
        }
        return NutritionEntry(date: time, nutrition: today ?? .empty)
    }
}

private struct NutritionSummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "expotion.lock.nutrition", provider: NutritionTimeline()) { entry in
            NutritionCard(nutrition: entry.nutrition, compact: true)
                .padding(.horizontal, 2)
                .containerBackground(for: .widget) { Color.clear }
                .widgetURL(NutritionShortcut.diary.url)
        }
        .configurationDisplayName("Сводка КБЖУ")
        .description("Калории, белки, жиры и углеводы за день. Быстрый доступ к дневнику и сканеру.")
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

private struct AddMealWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "expotion.lock.addMeal", provider: NutritionTimeline()) { _ in
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "plus")
                    .font(.system(size: 26, weight: .semibold))
            }
            .accessibilityLabel("Добавить приём")
            .containerBackground(for: .widget) { Color.clear }
            .widgetURL(NutritionShortcut.meal.url)
        }
        .configurationDisplayName("Добавить приём")
        .description("Открывает добавление приёма пищи.")
        .supportedFamilies([.accessoryCircular])
        .contentMarginsDisabled()
    }
}

private struct CalorieRingWidget: Widget {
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

private struct NutritionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NutritionActivityAttributes.self) { context in
            NutritionCard(
                nutrition: Calendar.current.isDateInToday(context.state.day) ? context.state : .empty,
                compact: false
            )
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .activityBackgroundTint(Color(uiColor: .secondarySystemBackground))
            .activitySystemActionForegroundColor(.primary)
            .widgetURL(NutritionShortcut.diary.url)
        } dynamicIsland: { _ in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) { EmptyView() }
            } compactLeading: {
                EmptyView()
            } compactTrailing: {
                EmptyView()
            } minimal: {
                EmptyView()
            }
        }
    }
}

private struct NutritionCard: View {
    let nutrition: NutritionSnapshot
    let compact: Bool

    var body: some View {
        HStack(spacing: compact ? 6 : 14) {
            CalorieRing(nutrition: nutrition, compact: compact)
                .frame(width: compact ? 46 : 86, height: compact ? 46 : 86)

            VStack(spacing: compact ? 3 : 6) {
                MacroBar(label: "Б", name: "Белки", value: nutrition.protein, goal: nutrition.proteinGoal,
                         mode: nutrition.goalMode, color: compact ? .primary : .blue, compact: compact)
                MacroBar(label: "Ж", name: "Жиры", value: nutrition.fat, goal: nutrition.fatGoal,
                         mode: nutrition.goalMode, color: compact ? .primary : .orange, compact: compact)
                MacroBar(label: "У", name: "Углеводы", value: nutrition.carbs, goal: nutrition.carbGoal,
                         mode: nutrition.goalMode, color: compact ? .primary : .purple, compact: compact)
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: compact ? 4 : 7) {
                shortcut(.barcode, symbol: "barcode.viewfinder", title: "Штрихкод")
                shortcut(.meal, symbol: "plus", title: "Добавить приём")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func shortcut(_ action: NutritionShortcut, symbol: String, title: String) -> some View {
        Link(destination: action.url) {
            Image(systemName: symbol)
                .font(.system(size: compact ? 11 : 17, weight: .semibold))
                .frame(width: compact ? 22 : 40, height: compact ? 22 : 40)
                .background(.primary.opacity(compact ? 0.12 : 0.08), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

private struct CalorieRing: View {
    let nutrition: NutritionSnapshot
    let compact: Bool

    private var strokeWidth: CGFloat { compact ? 3 : 5 }

    var body: some View {
        let progress = nutrition.calorieProgress
        let dimsBase = compact && progress.mode != .gain && progress.overflow > 0
        ZStack {
            CalorieProgressRing(
                progress: progress,
                width: strokeWidth,
                track: .primary.opacity(0.16),
                baseStyle: compact ? Color.primary.opacity(dimsBase ? 0.55 : 1) : .green
            )
            VStack(spacing: compact ? 1 : 3) {
                Text(progress.ratio, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: compact ? 11 : 21, weight: .semibold))
                Text(nutrition.calories, format: .number.precision(.fractionLength(0)))
                    .font(.system(size: compact ? 9 : 14, weight: .medium))
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .padding(.horizontal, compact ? 7 : 13)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Калории")
        .accessibilityValue(
            "\(progress.ratio.formatted(.percent.precision(.fractionLength(0)))) от дневной цели, \(nutrition.calories.formatted(.number.precision(.fractionLength(0)))) из \(nutrition.calorieGoal.formatted(.number.precision(.fractionLength(0)))) ккал"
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
        let dimsBase = compact && progress.mode != .gain && progress.overflow > 0
        VStack(spacing: compact ? 1 : 3) {
            HStack(spacing: 2) {
                Text(label)
                    .fontWeight(.semibold)
                Spacer(minLength: 2)
                Text("\(value.formatted(.number.precision(.fractionLength(0)))) / \(goal.formatted(.number.precision(.fractionLength(0))))")
                    .monospacedDigit()
            }
            .font(.system(size: compact ? 9 : 12))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            NutritionProgressBar(
                progress: progress,
                color: color.opacity(dimsBase ? 0.55 : 1),
                track: .primary.opacity(0.14),
                height: compact ? 2 : 4
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue("\(value.formatted(.number.precision(.fractionLength(0)))) из \(goal.formatted(.number.precision(.fractionLength(0)))) г")
    }
}
