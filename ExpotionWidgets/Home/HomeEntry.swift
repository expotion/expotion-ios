import Foundation
import ExpotionDomain
import WidgetKit

struct HomeEntry: TimelineEntry {
    let date: Date
    let widgetsEnabled: Bool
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

    var tabs: [HomePage] {
        var result: [HomePage] = [.meals]
        if data.allowsWeight { result.append(.weight) }
        if data.hasRoutinePage { result.append(.routine) }
        return result
    }

    init(date: Date, data: HomeData, nutrition: NutritionSnapshot, tall: Bool, config: DiaryConfiguration, family: WidgetFamily = .systemLarge, preview: Bool = false, widgetsEnabled: Bool = true) {
        self.date = date
        self.widgetsEnabled = widgetsEnabled
        self.data = data
        self.nutrition = nutrition
        self.tall = tall
        self.family = family
        self.smallContent = config.smallContent == .weight && !data.allowsWeight ? .calories : config.smallContent
        let key = "home.page.\(family.rawValue).\(data.expert).\(config.start.rawValue).\(config.bottom.rawValue)"
        self.key = key
        let selection = preview ? nil : HomeSelectionStore(key: key)
        weightPeriod = selection?.period ?? .week
        choosingPeriod = selection?.choosingPeriod ?? false
        let requested = selection?.page ?? config.start
        let routine = data.hasRoutinePage
        if requested == .automatic || (requested == .routine && !routine) || (requested == .weight && !data.allowsWeight) {
            page = data.expert && routine ? .routine : (data.expert && data.allowsWeight && data.hasWeight ? .weight : .meals)
        } else {
            page = requested
        }
        if config.bottom == .water && data.features?.fullAccess == false {
            footer = .search
        } else {
            footer = config.bottom == .automatic ? (tall || data.expert ? .actions : .week) : config.bottom
        }
    }
}

extension HomeEntry {
    static func make(_ date: Date, config: DiaryConfiguration, family: WidgetFamily, tall: Bool, preview: Bool) -> Self {
        let cached = preview ? nil : NutritionSurfaceStore.load()
        let current = cached.flatMap { Calendar.current.isDate($0.day, inSameDayAs: date) ? $0 : nil }
        var data = preview ? HomeData.preview : HomeData.load()?.rolled(to: date) ?? .empty(on: date)
        if !preview && (!NutritionSurfaceStore.widgetsEnabled || (data.features ?? cached?.features)?.at(date).fullAccess == false) {
            return HomeEntry(date: date, data: .empty(on: date), nutrition: .empty(on: date),
                             tall: tall, config: config, family: family, widgetsEnabled: false)
        }
        if !preview, data.allowsRoutine, let inbox = RoutineInbox.shared { data = inbox.overlay(data) }
        return HomeEntry(date: date, data: data, nutrition: preview ? .preview : current ?? .empty(on: date),
                         tall: tall, config: config, family: family, preview: preview)
    }
}

extension HomeEntry {
    static let names = MealType.allCases.map(\.title)
    static let routes: [NutritionShortcut] = MealType.allCases.map { meal in
        switch meal {
        case .breakfast: .breakfast
        case .lunch: .lunch
        case .dinner: .dinner
        case .snack: .snack
        }
    }

    var mealIndex: Int { MealSchedule.index(at: date) }

    var destination: NutritionShortcut {
        guard family == .systemSmall else { return .diary }
        switch smallContent {
        case .meal: return Self.routes[mealIndex]
        case .weight: return .weight
        case .calories: return .meal
        }
    }
}

private extension HomeData {
    var hasRoutinePage: Bool { allowsRoutine && !tasks.isEmpty }
}
