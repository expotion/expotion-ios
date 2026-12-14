import SwiftUI

enum ProfileRoute: Hashable {
    case account, proSettings, activitySettings, cache, consents
}

enum TrackerTab: String, CaseIterable {
    case diary, dashboard, routine, profile

    func isVisible(in features: FeatureAccess) -> Bool {
        switch self {
        case .diary, .profile: true
        case .dashboard: features.fullAccess && features.weight
        case .routine: features.fullAccess && features.routine
        }
    }

    var title: String {
        switch self {
        case .diary: "Дневник"
        case .dashboard: "Дашборд"
        case .routine: "Рутина"
        case .profile: "Профиль"
        }
    }

    var icon: String {
        switch self {
        case .diary: "book"
        case .dashboard: "chart.xyaxis.line"
        case .routine: "checklist"
        case .profile: "person.crop.circle"
        }
    }
}

enum TrackerSheet {
    case portion(Product), edit(Entry), product, weight(Date), voice, recipe

    func detents(expert: Bool) -> Set<PresentationDetent> {
        switch self {
        case .weight: [.height(expert ? 410 : 330), .large]
        default: [.large]
        }
    }
}
