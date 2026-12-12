import SwiftUI
import UIKit

@MainActor
@Observable
final class NutritionShortcutRouter {
    struct Request: Equatable {
        let shortcut: NutritionShortcut
        let id = UUID()
    }

    static let shared = NutritionShortcutRouter()
    private(set) var pending: Request?

    func open(_ shortcut: NutritionShortcut) {
        pending = Request(shortcut: shortcut)
    }

    @discardableResult
    func open(_ item: UIApplicationShortcutItem) -> Bool {
        switch item.type {
        case "ru.expcalc.meal": open(.meal)
        case "ru.expcalc.barcode": open(.barcode)
        default: return false
        }
        return true
    }

    func takePendingRequest() -> Request? {
        let request = pending
        pending = nil
        return request
    }
}
