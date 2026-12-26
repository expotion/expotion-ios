import AppIntents
import WidgetKit

enum HomePage: String, AppEnum {
    case automatic, meals, weight, routine
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Раздел"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .automatic: "Автоматически", .meals: "Приёмы пищи", .weight: "Вес", .routine: "Рутина"
    ]
    var label: String {
        switch self {
        case .automatic: L("Автоматически")
        case .meals: L("Приёмы пищи")
        case .weight: L("Вес")
        case .routine: L("Рутина")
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
