import notify
import AppIntents
import WidgetKit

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
        guard NutritionSurfaceStore.widgetsEnabled, let inbox = RoutineInbox.shared else { throw CancellationError() }
        try inbox.toggle(day: day, session: session, id: taskID)
        notify_post(RoutineInbox.identifier)
        RoutineInbox.schedule()
        WidgetCenter.shared.reloadTimelines(ofKind: RoutineWidget.kind)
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
        let data = HomeData.load()?.rolled(to: .now)
        guard NutritionSurfaceStore.widgetsEnabled, data?.features?.fullAccess != false,
              page != .weight || data?.allowsWeight == true,
              page != .routine || data?.allowsRoutine == true else { throw CancellationError() }
        HomeSelectionStore(key: key).choose(page)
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
        guard NutritionSurfaceStore.widgetsEnabled,
              HomeData.load()?.rolled(to: .now).allowsWeight == true else { throw CancellationError() }
        HomeSelectionStore(key: key).choosePeriod(selection)
        WidgetCenter.shared.reloadTimelines(ofKind: HomeDiaryWidget.kind)
        return .result()
    }
}
