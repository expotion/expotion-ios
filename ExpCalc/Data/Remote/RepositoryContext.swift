import Foundation

/// One diary cache per identity. Replay bypasses local fallbacks but shares the same cache.
struct RepositoryContext: Sendable {
    let session: HTTPSession
    let diary: DiaryCache
    var replaying = false

    let connection: HTTPConnectionEvents?

    init(session: HTTPSession, connection: HTTPConnectionEvents?) {
        self.connection = session.managedConnection ? connection : nil
        self.session = session
        diary = DiaryCache(userID: session.userID, environment: session.cacheEnvironment)
    }

    var http: HTTPClient {
        HTTPClient(
            transport: RoutedHTTPTransport(session: session),
            connection: connection,
            replaying: replaying
        )
    }

    // Legacy storage and synchronization interfaces still accept a session-scoped client.
    var storageClient: APIClient { APIClient(context: self) }

    func localFallback<T>(_ remote: () async throws -> T, local: () async throws -> T) async throws -> T {
        guard !replaying, session.userID != nil else { return try await remote() }
        if await OfflineStore.shared.isOffline(api: storageClient) { return try await local() }
        do { return try await remote() }
        catch {
            // Only enqueue writes that could not reach a server.
            guard session.managedConnection, !Task.isCancelled,
                  (error as? APIError) == .noReadyRoute ||
                    [URLError.Code.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed].contains((error as? URLError)?.code ?? .unknown)
            else { throw error }
            return try await local()
        }
    }

    func metricRead<T: Sendable>(_ fetch: () async throws -> T) async throws -> T? {
        if await OfflineStore.shared.isOffline(api: storageClient) { return nil }
        do { return try await fetch() }
        catch {
            guard session.managedConnection, session.userID != nil, !Task.isCancelled, HTTPPolicy.needsCheck(error) else { throw error }
            return nil
        }
    }
}
