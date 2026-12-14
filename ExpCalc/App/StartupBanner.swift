import Foundation

struct StartupBanner: Identifiable, Sendable {
    let id: String
    let html: String
    let expiresAt: Date

    static func fetch() async -> StartupBanner? {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 2
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        // Include readiness probes and the fallback in a single launch budget.
        return await withTaskGroup(of: StartupBanner?.self) { group in
            defer { group.cancelAll() }
            group.addTask {
                try? await Task.sleep(for: .seconds(5))
                return nil
            }
            group.addTask {
                let routes = HTTPSession.usesProductionRoutes ? APIRoutes.production : nil
                return await fetch(routes: routes) { request in
                    try await session.data(for: request, delegate: APIRequestRedirectDelegate.shared)
                }
            }
            return await group.next() ?? nil
        }
    }

    static func fetch(
        routes: APIRoutes?,
        load: @Sendable (URLRequest) async throws -> (Data, URLResponse)
    ) async -> StartupBanner? {
        var previous: URL?
        for _ in 0..<2 {
            guard !Task.isCancelled else { return nil }
            let origin: URL
            if let routes {
                guard let next = try? await routes.origin(excluding: previous) else { return nil }
                origin = next
            } else {
                origin = HTTPSession.development
            }
            let url = origin.appending(path: "api/startup-banner")
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 2)
            request.httpShouldHandleCookies = false
            request.setValue("no-cache, no-store", forHTTPHeaderField: "Cache-Control")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            do {
                let (body, response) = try await load(request)
                guard !Task.isCancelled, let http = response as? HTTPURLResponse, http.url == url else { return nil }
                if !(500...599).contains(http.statusCode) && http.statusCode != 408 {
                    // A disabled or withdrawn notice must never be revived by a second route.
                    guard http.statusCode == 200,
                          (Int(http.value(forHTTPHeaderField: "Age") ?? "0") ?? 1) == 0,
                          !["HIT", "STALE", "UPDATING", "REVALIDATED"].contains(http.value(forHTTPHeaderField: "CF-Cache-Status")?.uppercased() ?? "")
                    else { return nil }
                    return decode(body)
                }
            } catch {
                guard APIRoutes.shouldSwitch(after: error) else { return nil }
            }
            guard routes != nil else { return nil }
            previous = origin
        }
        return nil
    }

    static func decode(_ body: Data, now: Date = .now) -> StartupBanner? {
        struct Payload: Decodable {
            let id: String
            let html: String
            let expiresAt: String
        }
        guard body.count <= 400 * 1024, // Includes JSON escapes.
              let payload = try? JSONDecoder().decode(Payload.self, from: body),
              !payload.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              payload.html.utf8.count <= 64 * 1024,
              !payload.html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let expiry = (try? Date(payload.expiresAt, strategy: .iso8601)) ??
                (try? Date(payload.expiresAt, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))),
              expiry > now else { return nil }
        return StartupBanner(id: payload.id, html: payload.html, expiresAt: expiry)
    }
}
