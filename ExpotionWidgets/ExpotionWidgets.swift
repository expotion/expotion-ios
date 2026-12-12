import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ExpotionWidgets: WidgetBundle {
    var body: some Widget {
        HomeCaloriesWidget()
        HomeWeightWidget()
        HomeDiaryWidget()
        NutritionSummaryWidget()
        AddMealWidget()
        CalorieRingWidget()
        RoutineWidget()
        BarcodeWidget()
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
        let cached = NutritionSurfaceStore.load()
        if var cached, Calendar.current.isDate(cached.day, inSameDayAs: time) {
            if let home = HomeData.load(), home.expert, Calendar.current.isDate(home.day, inSameDayAs: time),
               let inbox = RoutineInbox.shared {
                cached.upcomingRoutines = inbox.overlay(home).tasks.lazy.filter { !$0.completed }.prefix(4).map(\.title)
            }
            return NutritionEntry(date: time, nutrition: cached)
        }
        return NutritionEntry(date: time, nutrition: .empty(on: time))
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
        .description("Показывает калории, белки, жиры и углеводы за день.")
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

private struct AddMealWidget: Widget {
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

private struct BarcodeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "expotion.lock.barcode", provider: NutritionTimeline()) { _ in
            CircularShortcut(symbol: "barcode.viewfinder", title: "Сканер штрихкода", action: .barcode)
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

private struct RoutineWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "expotion.lock.routine", provider: NutritionTimeline()) { entry in
            RoutineGoalList(titles: entry.nutrition.upcomingRoutines ?? [], compact: true)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .containerBackground(for: .widget) { Color.clear }
                .widgetURL(NutritionShortcut.routine.url)
        }
        .configurationDisplayName("Цели рутины")
        .description("Показывает до трёх ближайших незакрытых целей и открывает рутину.")
        .supportedFamilies([.accessoryRectangular])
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
            NutritionLiveActivityCard(
                nutrition: Calendar.current.isDateInToday(context.state.day) ? context.state : .empty
            )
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

private struct NutritionLiveActivityCard: View {
    let nutrition: NutritionSnapshot

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @Environment(\.isActivityFullscreen) private var isFullscreen
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var showsGlass: Bool { !isLuminanceReduced && !isFullscreen && !reduceTransparency }
    private var glassTint: Color {
        colorScheme == .dark ? .white.opacity(0.24) : .black.opacity(0.30)
    }

    var body: some View {
        NutritionCard(nutrition: nutrition, compact: false)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background {
                if showsGlass {
                    Color.clear
                        .glassEffect(.regular.tint(glassTint), in: .rect(cornerRadius: 24))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .activityBackgroundTint(Color(uiColor: .secondarySystemBackground).opacity(showsGlass ? 0.20 : 1))
    }
}

private struct NutritionCard: View {
    let nutrition: NutritionSnapshot
    let compact: Bool

    var body: some View {
        HStack(spacing: compact ? 6 : 14) {
            CalorieRing(nutrition: nutrition, compact: compact)
                .frame(width: compact ? 46 : 86, height: compact ? 46 : 86)

            Group {
                if !compact, let routineTitles = nutrition.routineTitles {
                    Link(destination: NutritionShortcut.routine.url) {
                        RoutineGoalList(titles: routineTitles, compact: compact)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Открывает рутину")
                } else {
                    macros
                }
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: compact ? 4 : 7) {
                shortcut(.barcode, symbol: "barcode.viewfinder", title: "Штрихкод")
                shortcut(.meal, symbol: "plus", title: "Добавить приём")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var macros: some View {
        VStack(spacing: compact ? 3 : 6) {
            MacroBar(label: "Б", name: "Белки", value: nutrition.protein, goal: nutrition.proteinGoal,
                     mode: nutrition.goalMode, color: compact ? .primary : .blue, compact: compact)
            MacroBar(label: "Ж", name: "Жиры", value: nutrition.fat, goal: nutrition.fatGoal,
                     mode: nutrition.goalMode, color: compact ? .primary : .orange, compact: compact)
            MacroBar(label: "У", name: "Углеводы", value: nutrition.carbs, goal: nutrition.carbGoal,
                     mode: nutrition.goalMode, color: compact ? .primary : .purple, compact: compact)
        }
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

private struct RoutineGoalList: View {
    let titles: [String]
    let compact: Bool

    var body: some View {
        let visibleTitles = Array(titles.prefix(compact ? 3 : 4))
        VStack(alignment: .leading, spacing: compact ? 2 : 4) {
            if visibleTitles.isEmpty {
                Text("Нет незакрытых целей")
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else {
                ForEach(visibleTitles.indices, id: \.self) { index in
                    HStack(spacing: compact ? 3 : 6) {
                        Image(systemName: "circle")
                            .font(.system(size: compact ? 6 : 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(visibleTitles[index])
                            .lineLimit(1)
                    }
                }
            }
        }
        .font(.system(size: compact ? 10 : 14, weight: .medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Цели рутины")
        .accessibilityValue(visibleTitles.isEmpty ? "Нет незакрытых целей" : visibleTitles.joined(separator: ", "))
    }
}

struct CalorieRing: View {
    let nutrition: NutritionSnapshot
    let compact: Bool

    var lineWidth: CGFloat? = nil
    static let homeStrokeRatio: CGFloat = 0.09
    private var strokeWidth: CGFloat { lineWidth ?? (compact ? 3 : 5) }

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

struct MacroBar: View {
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
