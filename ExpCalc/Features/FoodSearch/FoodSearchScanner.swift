import Foundation
import Observation

@MainActor
@Observable
final class FoodSearchScanner {
    private enum Page { case camera, manual }
    private var page: Page?
    private var openedOnEntry: Bool
    @ObservationIgnored private var lookup: Task<Void, Never>?
    private(set) var resolving = false
    var errorMessage: String?

    init(opensScanner: Bool) {
        openedOnEntry = opensScanner
        page = opensScanner ? .camera : nil
    }

    var showsCamera: Bool { page == .camera }
    var showsManualBarcode: Bool { page == .manual }
    var showsEntryCamera: Bool { openedOnEntry && showsCamera }

    func showCamera() { page = .camera }

    func showManualInput() {
        cancel()
        page = .manual
    }

    func completed() {
        page = nil
        openedOnEntry = false
    }

    func dismiss(closeSearch: () -> Void) {
        cancel()
        if openedOnEntry { closeSearch() }
        else { page = nil }
    }

    func resolve(
        _ barcode: String,
        fromCamera: Bool,
        using resolveProduct: @escaping @MainActor (String) async throws -> Product?,
        onMatch: @escaping (Product) -> Void,
        onMissing: @escaping () -> Void
    ) {
        guard !resolving else { return }
        resolving = true
        lookup = Task {
            defer {
                if !Task.isCancelled {
                    resolving = false
                    lookup = nil
                }
            }
            do {
                let product = try await resolveProduct(barcode)
                try Task.checkCancellation()
                if let product {
                    if fromCamera { completed() }
                    onMatch(product)
                } else {
                    onMissing()
                }
            } catch where !Task.isCancelled {
                errorMessage = ConnectionRegion.inlineMessage(for: error)
            } catch {}
        }
    }

    func cancel() {
        lookup?.cancel()
        lookup = nil
        resolving = false
    }
}
