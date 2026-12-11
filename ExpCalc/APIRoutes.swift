import Foundation
import Network

final class APIRequestRedirectDelegate: NSObject, URLSessionTaskDelegate {
    static let shared = APIRequestRedirectDelegate()

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }
}

actor APIRoutes {
    typealias Probe = @Sendable (URL) async -> Bool

    static let production: APIRoutes = {
        let monitor = NWPathMonitor()
        let routes = APIRoutes(
            origins: [
                URL(string: "https://api-primary.expotion.tech")!,
                URL(string: "https://api-primary-cf.expotion.tech")!,
                URL(string: "https://api-kz.expotion.tech")!,
                URL(string: "https://api-kz-cf.expotion.tech")!,
                URL(string: "https://api-reserve.expotion.tech")!,
                URL(string: "https://api-reserve-cf.expotion.tech")!,
            ],
            monitor: monitor,
            probe: probeReadiness
        )
        monitor.pathUpdateHandler = { [weak routes] path in
            let connected = path.status != .unsatisfied
            Task { await routes?.pathUpdated(connected: connected) }
        }
        monitor.start(queue: DispatchQueue(label: "tech.expotion.api-path"))
        return routes
    }()

    private let origins: [URL]
    private let probe: Probe
    private let monitor: NWPathMonitor?
    private let clock = ContinuousClock()
    private var selection: (origin: URL, expires: ContinuousClock.Instant)?
    private var unavailableUntil: ContinuousClock.Instant?
    private var failedOrigins: [URL: ContinuousClock.Instant] = [:]
    private var pending: Task<URL?, Never>?
    private var generation = 0
    private var receivedInitialPath = false

    init(origins: [URL], monitor: NWPathMonitor? = nil, probe: @escaping Probe) {
        self.origins = origins
        self.monitor = monitor
        self.probe = probe
    }

    deinit { monitor?.cancel() }

    func origin() async throws -> URL {
        while true {
            try Task.checkCancellation()
            let now = clock.now
            if let selection, selection.expires > now { return selection.origin }
            if let unavailableUntil, unavailableUntil > now { throw APIError.noReadyRoute }

            let task = pending ?? beginProbe(at: now)
            let currentGeneration = generation
            let winner = await task.value
            guard generation == currentGeneration else { continue }
            if pending != nil {
                pending = nil
                selection = winner.map { ($0, clock.now.advanced(by: .seconds(30))) }
                unavailableUntil = winner == nil ? clock.now.advanced(by: .seconds(1)) : nil
            }
            try Task.checkCancellation()
            guard let winner else { throw APIError.noReadyRoute }
            return winner
        }
    }

    func failed(_ origin: URL) {
        guard selection?.origin == origin else { return }
        failedOrigins[origin] = clock.now.advanced(by: .seconds(10))
        invalidate()
        recheck()
    }

    func networkChanged() {
        failedOrigins.removeAll()
        invalidate()
    }

    private func pathUpdated(connected: Bool) {
        defer { receivedInitialPath = true }
        guard receivedInitialPath else { return }
        networkChanged()
        if connected { recheck() }
    }

    private func recheck() {
        Task { [weak self] in _ = try? await self?.origin() }
    }

    private func invalidate() {
        generation += 1
        pending?.cancel()
        pending = nil
        selection = nil
        unavailableUntil = nil
    }

    private func beginProbe(at now: ContinuousClock.Instant) -> Task<URL?, Never> {
        generation += 1
        failedOrigins = failedOrigins.filter { $0.value > now }
        let candidates = origins.filter { failedOrigins[$0] == nil }
        let probe = self.probe
        let task = Task<URL?, Never> {
            await withTaskGroup(of: URL?.self) { group -> URL? in
                for candidate in candidates {
                    group.addTask { await probe(candidate) ? candidate : nil }
                }
                for await candidate in group {
                    if let candidate {
                        group.cancelAll()
                        return candidate
                    }
                }
                return nil
            }
        }
        pending = task
        return task
    }

    private static func probeReadiness(_ origin: URL) async -> Bool {
        let url = origin.appending(path: "_expotion/ready")
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3)
        request.httpShouldHandleCookies = false
        request.setValue("no-cache, no-store", forHTTPHeaderField: "Cache-Control")

        do {
            let (body, response) = try await URLSession.shared.data(for: request, delegate: APIRequestRedirectDelegate.shared)
            guard let http = response as? HTTPURLResponse, http.url == url else { return false }
            return isReady(body: body, response: http)
        } catch {
            return false
        }
    }

    static func isReady(body: Data, response: HTTPURLResponse) -> Bool {
        let cached = ["HIT", "STALE", "UPDATING", "REVALIDATED"]
        let cacheStatus = response.value(forHTTPHeaderField: "CF-Cache-Status")?.uppercased() ?? ""
        return response.statusCode == 200
            && (Int(response.value(forHTTPHeaderField: "Age") ?? "") ?? 0) == 0
            && !cached.contains(cacheStatus)
            && String(decoding: body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "ready"
    }

    static func shouldSwitch(after error: Error) -> Bool {
        switch error {
        case APIError.failed(let status, _):
            return [408, 502, 503, 504].contains(status) || (520...527).contains(status)
        case let error as URLError:
            return [
                .timedOut, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
                .networkConnectionLost, .notConnectedToInternet, .secureConnectionFailed,
                .serverCertificateHasBadDate, .serverCertificateUntrusted,
                .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid,
            ].contains(error.code)
        default:
            return false
        }
    }
}
