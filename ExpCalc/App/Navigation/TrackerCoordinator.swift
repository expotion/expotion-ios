import SwiftUI

/// A single request describes the search overlay. Closing it clears all entry options.
struct TrackerSearchRoute {
    enum EntryPoint { case keyboard, barcode, menu }

    var entryPoint: EntryPoint = .keyboard
    var meal: MealType?
    var snapshot: FoodDiarySnapshot?
    var shortcutID: UUID?
}

@MainActor
@Observable
final class TrackerCoordinator {
    var activeTab: TrackerTab = .diary
    var profilePath: [ProfileRoute] = []
    var sheet: TrackerSheet?
    var isGoalsEditorOpen = false
    var isWaterDetailOpen = false
    var isDiaryCalendarOpen = false
    var createRoutineOnEntry = false
    private(set) var routineShortcutID: UUID?
    private(set) var search: TrackerSearchRoute?
    var isEntryScannerVisible = false

    private enum Pending {
        case shortcut(NutritionShortcutRouter.Request)
        case scanner
    }
    private var pending: Pending?

    private var hasModal: Bool {
        sheet != nil || isGoalsEditorOpen || isWaterDetailOpen || isDiaryCalendarOpen
    }

    var canPresentGoalSetup: Bool {
        activeTab == .diary && search == nil && !isEntryScannerVisible && pending == nil && !hasModal
    }

    var showsComposer: Bool {
        activeTab != .routine && (activeTab != .profile || profilePath.isEmpty)
    }

    func selectAction(_ action: TrackerQuickAction, day: Date, features: FeatureAccess) {
        guard features.fullAccess else { return }
        switch action {
        case .weight where features.weight: sheet = .weight(day)
        case .recipe where features.recipes: sheet = .recipe
        case .product where features.products: sheet = .product
        case .voice where features.voice: sheet = .voice
        case .barcode where features.barcode:
            if sheet == nil {
                openSearch(.init(entryPoint: .barcode))
            } else {
                pending = .scanner
                sheet = nil
            }
        default: break
        }
    }

    /// Access can change while a modal is presented, including after a trial expires.
    func reconcile(features: FeatureAccess) {
        if !activeTab.isVisible(in: features) { activeTab = .diary }
        if !TrackerTab.routine.isVisible(in: features) { createRoutineOnEntry = false }
        if !features.water { isWaterDetailOpen = false }
        if (!features.barcode || !features.fullAccess) && (search?.entryPoint == .barcode || isEntryScannerVisible) {
            closeSearch()
        }
        switch sheet {
        case .weight where !features.weight || !features.fullAccess,
             .product where !features.products || !features.fullAccess,
             .voice where !features.voice || !features.fullAccess,
             .recipe where !features.recipes || !features.fullAccess:
            sheet = nil
        default: break
        }
    }

    func openSearch(_ route: TrackerSearchRoute = .init()) {
        let scanner = route.entryPoint == .barcode
        withAnimation(scanner ? .easeInOut(duration: 0.25) : nil) {
            isEntryScannerVisible = scanner
            search = route
        }
    }

    func closeSearch() {
        search = nil
        isEntryScannerVisible = false
    }

    func open(_ request: NutritionShortcutRouter.Request, features: FeatureAccess) {
        guard request.shortcut != .water || features.water else { return }
        let waitsForDismissal = hasModal || pending != nil
        activeTab = .diary
        isDiaryCalendarOpen = false
        isWaterDetailOpen = false
        closeSearch()
        sheet = nil
        isGoalsEditorOpen = false

        // A second shortcut during dismissal supersedes the first.
        if waitsForDismissal {
            pending = .shortcut(request)
        } else {
            present(request, features: features)
        }
    }

    func resumeAfterDismissal(features: FeatureAccess) {
        guard !hasModal, let next = pending else { return }
        pending = nil
        switch next {
        case .shortcut(let request): present(request, features: features)
        case .scanner: selectAction(.barcode, day: .now, features: features)
        }
    }

    private func present(_ request: NutritionShortcutRouter.Request, features: FeatureAccess) {
        switch request.shortcut {
        case .diary: break
        case .routine, .addRoutine:
            if TrackerTab.routine.isVisible(in: features) {
                createRoutineOnEntry = request.shortcut == .addRoutine
                routineShortcutID = request.id
                activeTab = .routine
            }
        case .weight: selectAction(.weight, day: .now, features: features)
        case .voice: selectAction(.voice, day: .now, features: features)
        case .water: isWaterDetailOpen = features.water
        case .meal, .barcode, .breakfast, .lunch, .dinner, .snack, .more:
            guard request.shortcut != .barcode || (features.fullAccess && features.barcode) else { return }
            let entry: TrackerSearchRoute.EntryPoint = switch request.shortcut {
            case .barcode: .barcode
            case .more where features.fullAccess && (features.weight || features.recipes || features.products || features.voice || features.barcode): .menu
            default: .keyboard
            }
            openSearch(.init(entryPoint: entry, meal: MealType(rawValue: request.shortcut.rawValue),
                             shortcutID: request.id))
        }
    }
}
