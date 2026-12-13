import Foundation

enum ConnectionCheck {
    static let presentationDelay: Duration = .seconds(5)
    static let seconds = 25

    // Use the active session without dispatching more connectivity events.
    // Never replay a mutation or an authentication challenge as a health check.
    static func verifyReads(_ reads: [APIRequest], using transport: any HTTPTransport) async -> Bool {
        let safeReads = reads.filter { $0.isRead && !$0.isAuthentication && $0.body == nil }
        let fallback = APIRequest(path: "auth/session", method: "GET", query: [],
                                  contentType: nil, body: nil, timeout: HTTPPolicy.readTimeout)
        for request in safeReads.isEmpty ? [fallback] : safeReads {
            guard !Task.isCancelled else { return false }
            do { _ = try await transport.data(for: request) }
            catch {
                if HTTPPolicy.needsCheck(error) || Task.isCancelled { return false }
            }
        }
        return !Task.isCancelled
    }

    static func probe(_ origin: URL) async -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-offlineDiaryFixture") { return false }
        if ProcessInfo.processInfo.arguments.contains(where: { ["-recoverGuestFixture", "-recoverEntriesFixture"].contains($0) }) { return true }
        #endif
        guard origin == HTTPSession.development else {
            return await APIRoutes.probeReadiness(origin)
        }
        // The development server has no /_expotion/ready. A 401 is expected without credentials.
        let url = origin.appending(path: "api/auth/session")
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3)
        request.httpShouldHandleCookies = false
        guard let (_, response) = try? await URLSession.shared.data(
            for: request, delegate: APIRequestRedirectDelegate.shared
        ), let http = response as? HTTPURLResponse, http.url == url else { return false }
        return http.statusCode == 401 || http.statusCode == 200
    }

    // Race only lightweight probes. A single winner may retry the diary once per interval.
    static func confirmedRecovery(
        origins: [URL], timeout: Duration = .seconds(seconds), interval: Duration = .seconds(5),
        probe: @escaping APIRoutes.Probe = { await ConnectionCheck.probe($0) },
        confirm: @MainActor @Sendable () async -> Bool
    ) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while !Task.isCancelled, clock.now < deadline {
            let ready = await waitForRecovery(origins: origins, timeout: deadline - clock.now,
                                              interval: interval, probe: probe)
            guard ready, !Task.isCancelled else { return false }
            if await confirm() { return true }
            try? await Task.sleep(until: min(deadline, clock.now + interval), clock: clock)
        }
        return false
    }

    static func waitForRecovery(
        origins: [URL], timeout: Duration = .seconds(seconds), interval: Duration = .seconds(5),
        probe: @escaping APIRoutes.Probe = { await ConnectionCheck.probe($0) }
    ) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        return await withTaskGroup(of: Bool.self) { group in
            defer { group.cancelAll() }
            group.addTask {
                try? await Task.sleep(until: deadline, clock: clock)
                return false
            }
            for origin in origins {
                group.addTask {
                    while !Task.isCancelled, clock.now < deadline {
                        let next = clock.now.advanced(by: interval)
                        if await probe(origin) { return !Task.isCancelled && clock.now < deadline }
                        try? await Task.sleep(until: next, clock: clock)
                    }
                    return false
                }
            }
            return await group.next() == true
        }
    }
}
