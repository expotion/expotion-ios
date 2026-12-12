import Foundation

/// Only WidgetKit configuration choices live here. Keys match already installed widget instances.
struct HomeSelectionStore {
    let key: String
    var defaults: UserDefaults? = UserDefaults(suiteName: NutritionSurfaceStore.group)

    private var periodKey: String { key + ".period" }
    private var choosingPeriodKey: String { key + ".choosingPeriod" }

    var page: HomePage? { defaults?.string(forKey: key).flatMap(HomePage.init(rawValue:)) }
    var period: HomeWeightPeriod {
        defaults?.string(forKey: periodKey).flatMap(HomeWeightPeriod.init(rawValue:)) ?? .week
    }
    var choosingPeriod: Bool { defaults?.bool(forKey: choosingPeriodKey) ?? false }

    func choose(_ page: HomePage) {
        guard key.hasPrefix("home.page.") else { return }
        defaults?.set(page.rawValue, forKey: key)
        defaults?.removeObject(forKey: choosingPeriodKey)
    }

    func choosePeriod(_ selection: String) {
        guard key.hasPrefix("home.page.") else { return }
        if let period = HomeWeightPeriod(rawValue: selection) {
            defaults?.set(period.rawValue, forKey: periodKey)
        }
        defaults?.set(selection == "open", forKey: choosingPeriodKey)
    }
}
