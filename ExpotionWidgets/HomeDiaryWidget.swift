import notify
import AppIntents
import SwiftUI
import WidgetKit

enum HomePage: String, AppEnum {
    case automatic, meals, weight, routine
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Раздел"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .automatic: "Автоматически", .meals: "Приёмы пищи", .weight: "Вес", .routine: "Рутина"
    ]
    var label: String {
        switch self {
        case .automatic: "Автоматически"
        case .meals: "Приёмы пищи"
        case .weight: "Вес"
        case .routine: "Рутина"
        }
    }
}

enum HomeFooter: String, AppEnum {
    case automatic, week, water, search, actions
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Нижний блок"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .automatic: "Автоматически", .week: "График за неделю", .water: "Вода",
        .search: "Поиск и микрофон", .actions: "Быстрые действия"
    ]
}

enum SmallContent: String, AppEnum {
    case meal, calories, weight
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Показатель"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .meal: "Текущий приём", .calories: "Калории", .weight: "Вес"
    ]
}

struct DiaryConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Мой день"
    @Parameter(title: "Показатель", default: .meal) var smallContent: SmallContent

    static var parameterSummary: some ParameterSummary {
        Switch(.widgetFamily) {
            Case(.systemSmall) { Summary { \.$smallContent } }
            Case(.systemMedium) { Summary("Текущий приём и КБЖУ") }
            DefaultCase {
                Summary {
                    \.$start
                    \.$bottom
                }
            }
        }
    }

    @Parameter(title: "При открытии", default: .automatic) var start: HomePage
    @Parameter(title: "Нижний блок", default: .automatic) var bottom: HomeFooter
}

// Keep this intent in the extension target, just like the page selector.
struct HomeTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Изменить отметку рутины"
    static var isDiscoverable: Bool { false }

    @Parameter(title: "День") var day: Date
    @Parameter(title: "Сеанс") var session: String
    @Parameter(title: "Задача") var taskID: String

    init() {}
    init(day: Date, id: String, sessionID: UUID) {
        self.day = day
        session = sessionID.uuidString
        taskID = id
    }

    func perform() async throws -> some IntentResult {
        guard let inbox = RoutineInbox.shared else { throw CancellationError() }
        try inbox.toggle(day: day, session: session, id: taskID)
        notify_post(RoutineInbox.identifier)
        RoutineInbox.schedule()
        WidgetCenter.shared.reloadTimelines(ofKind: "expotion.lock.routine")
        return .result()
    }
}

struct ChooseHomePage: AppIntent {
    static let title: LocalizedStringResource = "Выбрать раздел дневника"
    static let isDiscoverable = false
    @Parameter(title: "Раздел") var page: HomePage
    @Parameter(title: "Виджет") var key: String

    init() {}
    init(_ page: HomePage, key: String) {
        self.page = page
        self.key = key
    }

    func perform() async throws -> some IntentResult {
        let defaults = UserDefaults(suiteName: NutritionSurfaceStore.group)
        defaults?.set(page.rawValue, forKey: key)
        defaults?.removeObject(forKey: key + ".choosingPeriod")
        WidgetCenter.shared.reloadTimelines(ofKind: HomeDiaryWidget.kind)
        return .result()
    }
}

struct ChooseWeightPeriod: AppIntent {
    static let title: LocalizedStringResource = "Период графика веса"
    static let isDiscoverable = false
    @Parameter(title: "Виджет") var key: String
    @Parameter(title: "Период") var selection: String

    init() {}
    init(key: String, period: HomeWeightPeriod? = nil) {
        self.key = key
        self.selection = period?.rawValue ?? "open"
    }

    func perform() async throws -> some IntentResult {
        guard key.hasPrefix("home.page.") else { return .result() }
        let defaults = UserDefaults(suiteName: NutritionSurfaceStore.group)
        if let period = HomeWeightPeriod(rawValue: selection) {
            defaults?.set(period.rawValue, forKey: key + ".period")
        }
        defaults?.set(selection == "open", forKey: key + ".choosingPeriod")
        WidgetCenter.shared.reloadTimelines(ofKind: HomeDiaryWidget.kind)
        return .result()
    }
}

struct HomeEntry: TimelineEntry {
    let date: Date
    let data: HomeData
    let nutrition: NutritionSnapshot
    let family: WidgetFamily
    let smallContent: SmallContent
    let tall: Bool
    let key: String
    let page: HomePage
    let footer: HomeFooter
    let weightPeriod: HomeWeightPeriod
    let choosingPeriod: Bool

    var tabs: [HomePage] { data.expert && !data.tasks.isEmpty ? [.meals, .weight, .routine] : [.meals, .weight] }

    init(date: Date, data: HomeData, nutrition: NutritionSnapshot, tall: Bool, config: DiaryConfiguration, family: WidgetFamily = .systemLarge, preview: Bool = false) {
        self.date = date
        self.data = data
        self.nutrition = nutrition
        self.tall = tall
        self.family = family
        self.smallContent = config.smallContent
        let key = "home.page.\(family.rawValue).\(data.expert).\(config.start.rawValue).\(config.bottom.rawValue)"
        self.key = key
        let defaults = preview ? nil : UserDefaults(suiteName: NutritionSurfaceStore.group)
        weightPeriod = defaults?.string(forKey: key + ".period").flatMap(HomeWeightPeriod.init(rawValue:)) ?? .week
        choosingPeriod = defaults?.bool(forKey: key + ".choosingPeriod") ?? false
        let choice = defaults?.string(forKey: key)
        let requested = choice.flatMap(HomePage.init(rawValue:)) ?? config.start
        let routine = data.expert && !data.tasks.isEmpty
        if requested == .automatic || (requested == .routine && !routine) {
            page = routine ? .routine : (data.expert && data.hasWeight ? .weight : .meals)
        } else {
            page = requested
        }
        footer = config.bottom == .automatic ? (tall || data.expert ? .actions : .week) : config.bottom
    }
}

struct HomeProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> HomeEntry {
        entry(.now, DiaryConfiguration(), context, preview: true)
    }

    func snapshot(for configuration: DiaryConfiguration, in context: Context) async -> HomeEntry {
        entry(.now, configuration, context, preview: context.isPreview)
    }

    func timeline(for configuration: DiaryConfiguration, in context: Context) async -> Timeline<HomeEntry> {
        let now = Date.now
        let next = Calendar.current.dateInterval(of: .day, for: now)!.end
        var dates = [now]
        if context.family == .systemMedium || (context.family == .systemSmall && configuration.smallContent == .meal) {
            for hour in [4, 12, 17, 22] {
                if let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: now),
                   date > now && date < next { dates.append(date) }
            }
        }
        dates.append(next)
        return Timeline(entries: dates.map { entry($0, configuration, context) }, policy: .after(next))
    }

    private func entry(_ date: Date, _ config: DiaryConfiguration, _ context: Context, preview: Bool = false) -> HomeEntry {
        let tall: Bool
        if #available(iOS 27, *) { tall = context.family == .systemExtraLargePortrait } else { tall = false }
        return HomeEntry.make(date, config: config, family: context.family, tall: tall, preview: preview)
    }
}

extension HomeEntry {
    static func make(_ date: Date, config: DiaryConfiguration, family: WidgetFamily, tall: Bool, preview: Bool) -> Self {
        let cached = preview ? nil : NutritionSurfaceStore.load()
        let current = cached.flatMap { Calendar.current.isDate($0.day, inSameDayAs: date) ? $0 : nil }
        var data = preview ? HomeData.preview : HomeData.load()?.rolled(to: date) ?? .empty(on: date)
        if !preview, data.expert, let inbox = RoutineInbox.shared { data = inbox.overlay(data) }
        return HomeEntry(date: date, data: data, nutrition: preview ? .preview : current ?? .empty(on: date),
                         tall: tall, config: config, family: family, preview: preview)
    }
}

struct HomeDiaryWidget: Widget {
    nonisolated static let kind = "expotion.home.day"
    private var families: [WidgetFamily] {
        var sizes: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge]
        if #available(iOS 27, *) { sizes.append(.systemExtraLargePortrait) }
        return sizes
    }

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: DiaryConfiguration.self, provider: HomeProvider()) { entry in
            HomeDiaryView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(entry.destination.url)
        }
        .configurationDisplayName("Мой день")
        .description("КБЖУ, приёмы пищи, вес и рутина. Выбери раздел и нижний блок в настройках виджета.")
        .supportedFamilies(families)
        .contentMarginsDisabled()
    }
}

// Keep the configurable day widget and its installed instances. Give the other
// two small layouts their own gallery entries with fixed snapshots and routes.
enum QuickContent: String {
    case calories, weight

    func entry(at date: Date, preview: Bool) -> HomeEntry {
        let config = DiaryConfiguration()
        config.smallContent = self == .calories ? .calories : .weight
        return HomeEntry.make(date, config: config, family: .systemSmall, tall: false, preview: preview)
    }
}

private struct QuickHomeProvider: TimelineProvider {
    let content: QuickContent

    func placeholder(in context: Context) -> HomeEntry {
        content.entry(at: .now, preview: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (HomeEntry) -> Void) {
        completion(content.entry(at: .now, preview: context.isPreview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HomeEntry>) -> Void) {
        let now = Date.now
        let next = Calendar.current.dateInterval(of: .day, for: now)!.end
        completion(Timeline(entries: [now, next].map { content.entry(at: $0, preview: false) }, policy: .after(next)))
    }
}

struct HomeCaloriesWidget: Widget {
    var body: some WidgetConfiguration { QuickContent.calories.configuration }
}

struct HomeWeightWidget: Widget {
    var body: some WidgetConfiguration { QuickContent.weight.configuration }
}

private extension QuickContent {
    @MainActor var configuration: some WidgetConfiguration {
        let content = self
        return StaticConfiguration(kind: "expotion.home." + content.rawValue, provider: QuickHomeProvider(content: content)) { entry in
            HomeDiaryView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(entry.destination.url)
        }
        .configurationDisplayName(content == .calories ? "Калории" : "Вес")
        .description(content == .calories
            ? "Кольцо дневной цели и оставшиеся калории. Коснись, чтобы добавить еду."
            : "Последний замер за неделю. Коснись, чтобы записать вес.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}
