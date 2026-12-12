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

    static let productionOrigins = [
        URL(string: "https://api-primary.expotion.tech")!,
        URL(string: "https://api-primary-cf.expotion.tech")!,
        URL(string: "https://api-kz.expotion.tech")!,
        URL(string: "https://api-kz-cf.expotion.tech")!,
        URL(string: "https://api-reserve.expotion.tech")!,
        URL(string: "https://api-reserve-cf.expotion.tech")!,
        URL(string: "https://api-relay.expotion.tech")!,
        URL(string: "https://api-relay-cf.expotion.tech")!,
        URL(string: "https://api-zrh.expotion.tech")!,
        URL(string: "https://api-zrh-cf.expotion.tech")!,
    ]

    static let production: APIRoutes = {
        let monitor = NWPathMonitor()
        let routes = APIRoutes(
            origins: productionOrigins,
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
    private let lifetime: Duration
    private var ready: [URL] = []
    private var expires: ContinuousClock.Instant?
    private var unavailableUntil: ContinuousClock.Instant?
    private var failedOrigins: [URL: ContinuousClock.Instant] = [:]
    private var pending: Task<Void, Never>?
    private var waiters: [UUID: AsyncStream<Void>.Continuation] = [:]
    private var receivedInitialPath = false

    init(
        origins: [URL], monitor: NWPathMonitor? = nil, lifetime: Duration = .seconds(300),
        probe: @escaping Probe
    ) {
        self.origins = origins
        self.monitor = monitor
        self.lifetime = lifetime
        self.probe = probe
    }

    deinit {
        monitor?.cancel()
        pending?.cancel()
    }

    // One probe round per network, shared by every caller. Publish the first
    // healthy route immediately and keep the runner-up for slow reads.
    func origin(excluding excluded: URL? = nil) async throws -> URL {
        while true {
            try Task.checkCancellation()
            let now = clock.now
            if pending == nil, (expires ?? now) <= now {
                if let unavailableUntil, unavailableUntil > now { throw APIError.noReadyRoute }
                beginProbe(at: now)
            }
            if let candidate = ready.first(where: { $0 != excluded }) { return candidate }
            guard pending != nil else { throw APIError.noReadyRoute }

            // Cancellation detaches this caller without cancelling the shared probes.
            let id = UUID()
            let (updates, continuation) = AsyncStream<Void>.makeStream()
            waiters[id] = continuation
            for await _ in updates { break }
            waiters[id] = nil
        }
    }

    private func notifyWaiters() {
        for waiter in waiters.values { waiter.finish() }
        waiters.removeAll()
    }

    func prefer(_ winner: URL) {
        guard ready.contains(winner), ready.first != winner else { return }
        ready.removeAll { $0 == winner }
        ready.insert(winner, at: 0)
    }

    func failed(_ origin: URL) {
        guard ready.contains(origin) else { return }
        failedOrigins[origin] = clock.now.advanced(by: .seconds(10))
        ready.removeAll { $0 == origin }
        if pending == nil { beginProbe(at: clock.now) }
    }

    func networkChanged() {
        failedOrigins.removeAll()
        pending?.cancel()
        pending = nil
        ready.removeAll()
        expires = nil
        unavailableUntil = nil
        notifyWaiters()
    }

    private func pathUpdated(connected: Bool) {
        defer { receivedInitialPath = true }
        guard receivedInitialPath else { return }
        networkChanged()
        if connected { beginProbe(at: clock.now) }
    }

    private func beginProbe(at now: ContinuousClock.Instant) {
        failedOrigins = failedOrigins.filter { $0.value > now }
        let candidates = origins.filter { failedOrigins[$0] == nil }
        let probe = self.probe
        pending = Task { [weak self] in
            await withTaskGroup(of: URL?.self) { group in
                for candidate in candidates {
                    group.addTask { await probe(candidate) ? candidate : nil }
                }
                var first = true
                for await candidate in group {
                    guard !Task.isCancelled else { return }
                    guard let candidate else { continue }
                    if await self?.accept(candidate, first: first) == true {
                        first = false
                        if await self?.hasStandby == true {
                            group.cancelAll()
                            break
                        }
                    }
                }
                await self?.finishProbe(found: !first)
            }
        }
    }

    private var hasStandby: Bool { ready.count >= 2 }

    private func accept(_ origin: URL, first: Bool) -> Bool {
        guard !Task.isCancelled, failedOrigins[origin] == nil else { return false }
        if first { ready.removeAll() }
        ready.append(origin)
        expires = clock.now.advanced(by: lifetime)
        notifyWaiters()
        return true
    }

    private func finishProbe(found: Bool) {
        guard !Task.isCancelled else { return }
        pending = nil
        if !found || ready.isEmpty {
            ready.removeAll()
            expires = nil
            unavailableUntil = clock.now.advanced(by: .seconds(1))
        }
        notifyWaiters()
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
