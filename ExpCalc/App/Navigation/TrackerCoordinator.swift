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

    func selectAction(_ action: TrackerQuickAction, day: Date) {
        switch action {
        case .weight: sheet = .weight(day)
        case .recipe: sheet = .recipe
        case .product: sheet = .product
        case .voice: sheet = .voice
        case .barcode:
            if sheet == nil {
                openSearch(.init(entryPoint: .barcode))
            } else {
                pending = .scanner
                sheet = nil
            }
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

    func open(_ request: NutritionShortcutRouter.Request, expert: Bool) {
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
            present(request, expert: expert)
        }
    }

    func resumeAfterDismissal(expert: Bool) {
        guard !hasModal, let next = pending else { return }
        pending = nil
        switch next {
        case .shortcut(let request): present(request, expert: expert)
        case .scanner: openSearch(.init(entryPoint: .barcode))
        }
    }

    private func present(_ request: NutritionShortcutRouter.Request, expert: Bool) {
        switch request.shortcut {
        case .diary: break
        case .routine, .addRoutine:
            if expert {
                createRoutineOnEntry = request.shortcut == .addRoutine
                routineShortcutID = request.id
                activeTab = .routine
            } else {
                activeTab = .profile
                profilePath = [.proSettings]
            }
        case .weight: sheet = .weight(.now)
        case .voice: sheet = .voice
        case .water: isWaterDetailOpen = true
        case .meal, .barcode, .breakfast, .lunch, .dinner, .snack, .more:
            let entry: TrackerSearchRoute.EntryPoint = switch request.shortcut {
            case .barcode: .barcode
            case .more: .menu
            default: .keyboard
            }
            openSearch(.init(entryPoint: entry, meal: MealType(rawValue: request.shortcut.rawValue),
                             shortcutID: request.id))
        }
    }
}
