import Foundation
import Observation

@MainActor
@Observable
final class BarcodeLookupModel {
    private static let debounce: Duration = .milliseconds(280)

    var query: String
    var selectingRequest: Request?
    private(set) var response: Response?
    private var attempt = 0

    init(initialCode: String = "") {
        query = initialCode
    }

    var request: Request { Request(code: BarcodeQuery.exactCode(query), retry: attempt) }

    func retry() { attempt += 1 }

    func connectionRestored() {
        // Do not replay a POST whose response may have been lost.
        if response?.request == request, case .offline(retryWhenConnected: true)? = response?.outcome {
            retry()
        }
    }

    func lookup(_ request: Request, using api: any BarcodeResolving) async {
        guard let code = request.code else { return }
        do {
            try await Task.sleep(for: Self.debounce)
            let product = try await BarcodeQuery.lookup(code, api: api)
            try Task.checkCancellation()
            guard self.request == request else { return }
            response = Response(request: request, outcome: product.map(Outcome.found) ?? .missing)
        } catch where !Task.isCancelled {
            guard self.request == request else { return }
            let outcome: Outcome = ConnectionRegion.needsCheck(error)
                ? .offline(retryWhenConnected: (error as? APIError) == .noReadyRoute)
                : .failed
            response = Response(request: request, outcome: outcome)
        } catch {}
    }

    func resolveSelection(_ request: Request, using api: any BarcodeResolving) async -> Product? {
        guard let code = request.code else { return nil }
        defer {
            if selectingRequest == request { selectingRequest = nil }
        }
        do {
            let resolved = try await api.resolveBarcode(code)
            try Task.checkCancellation()
            guard self.request == request, selectingRequest == request else { return nil }
            if let resolved {
                return resolved
            } else {
                response = Response(request: request, outcome: .missing)
            }
        } catch where !Task.isCancelled {
            guard self.request == request, selectingRequest == request, !ConnectionRegion.needsCheck(error) else { return nil }
            response = Response(request: request, outcome: .failed)
        } catch {}
        return nil
    }

    struct Request: Equatable {
        let code: String?
        let retry: Int
    }

    struct Response {
        let request: Request
        let outcome: Outcome
    }

    enum Outcome {
        case found(Product)
        case missing
        case offline(retryWhenConnected: Bool)
        case failed
    }
}
