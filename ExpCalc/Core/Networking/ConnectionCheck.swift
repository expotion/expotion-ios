import Foundation

enum ConnectionCheck {
    static let seconds = 25

    static func probe(_ origin: URL) async -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-offlineDiaryFixture") { return false }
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
