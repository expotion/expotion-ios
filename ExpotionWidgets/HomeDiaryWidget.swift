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
        UserDefaults(suiteName: NutritionSurfaceStore.group)?.set(page.rawValue, forKey: key)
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
        let choice = preview ? nil : UserDefaults(suiteName: NutritionSurfaceStore.group)?.string(forKey: key)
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
        let cached = NutritionSurfaceStore.load()
        let current = cached.flatMap { Calendar.current.isDate($0.day, inSameDayAs: date) ? $0 : nil }
        let data = preview ? HomeData.preview : HomeData.load()?.rolled(to: date) ?? .empty(on: date)
        return HomeEntry(date: date, data: data, nutrition: preview ? .preview : current ?? .empty(on: date),
                         tall: tall, config: config, family: context.family, preview: preview)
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
