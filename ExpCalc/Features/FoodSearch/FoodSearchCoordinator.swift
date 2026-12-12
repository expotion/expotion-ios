import SwiftUI

enum FoodSheet: Equatable {
    case basket, voice(recordImmediately: Bool), recipe, weight
    case editor(name: String, barcode: String, label: LabelNutrition = LabelNutrition())
}

struct FoodSelection: Hashable {
    let product: Product

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.product.id == rhs.product.id }

    func hash(into hasher: inout Hasher) {
        hasher.combine(product.id)
    }
}

@MainActor
@Observable
final class FoodSearchCoordinator {
    enum SheetResult {
        case close
        case select(Product)
    }

    var path: [FoodSelection]
    var sheet: FoodSheet?
    var draftGrams: String?
    var draftMeal: MealType?
    var quickID: String?
    var focusOnEntry: Bool
    var editedSearch = false
    var hasScrolledSearch = false
    var resultScroll = ScrollPosition()

    @ObservationIgnored private var sheetResult: SheetResult?
    @ObservationIgnored private var resultOffset: CGFloat = 0
    @ObservationIgnored private var selectedResultOffset: CGFloat?
    @ObservationIgnored private var offsetToRestore: CGFloat?

    init(initialProduct: Product?, focusOnEntry: Bool) {
        path = initialProduct.map { [FoodSelection(product: $0)] } ?? []
        self.focusOnEntry = focusOnEntry
    }

    func dismissSheet(then result: SheetResult) {
        sheetResult = result
        sheet = nil
    }

    func takeSheetResult() -> SheetResult? {
        defer { sheetResult = nil }
        return sheetResult
    }

    func updateOffset(_ offset: CGFloat) {
        if path.isEmpty, offsetToRestore == nil { resultOffset = offset }
    }

    func rememberSelection() { selectedResultOffset = resultOffset }

    func restoreScroll() {
        if let offsetToRestore {
            resultScroll.scrollTo(y: offsetToRestore)
            self.offsetToRestore = nil
        }
    }

    func back(animated: Bool) {
        guard !path.isEmpty else { return }
        offsetToRestore = selectedResultOffset ?? resultOffset
        navigate(animated: animated) { path.removeLast() }
    }

    func present(_ product: Product, animated: Bool, resignFocus: () -> Void) {
        navigate(animated: animated) {
            resignFocus()
            path.append(FoodSelection(product: product))
        }
    }

    func returnToSearch() {
        quickID = nil
        draftGrams = nil
        draftMeal = nil
        navigate(animated: false) { path.removeAll() }
        resultScroll.scrollTo(edge: .top)
    }

    private func navigate(animated: Bool, _ update: () -> Void) {
        if animated { update(); return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction, update)
    }
}
