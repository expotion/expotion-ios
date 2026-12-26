import Foundation

extension Notification.Name {
    static let foodProductUpdated = Notification.Name("Expotion.foodProductUpdated")
}

/// One diary cache per identity. Replay bypasses local fallbacks but shares the same cache.
struct RepositoryContext: Sendable {
    let session: HTTPSession
    let diary: DiaryCache
    var replaying = false

    let connection: HTTPConnectionEvents?

    init(session: HTTPSession, connection: HTTPConnectionEvents?) {
        self.connection = session.managedConnection ? connection : nil
        self.session = session
        diary = DiaryCache(userID: session.storageID, environment: session.cacheEnvironment)
    }

    var http: HTTPClient {
        HTTPClient(
            transport: RoutedHTTPTransport(session: session),
            connection: connection,
            replaying: replaying
        )
    }

    func applyProductEdit(_ product: Product) async {
        await diary.replaceProduct(product)
        await OfflineStore.shared.refreshQueuedProduct(product, api: self)
        await LocalCatalog.shared.replace(id: product.id, with: product, api: self)
        await MainActor.run {
            NotificationCenter.default.post(name: .foodProductUpdated, object: diary, userInfo: ["product": product])
        }
    }

    func localFallback<T>(_ remote: () async throws -> T, local: () async throws -> T) async throws -> T {
        guard !replaying, session.storageID != nil else { return try await remote() }
        let offline = await OfflineStore.shared.isOffline(api: self)
        try Task.checkCancellation()
        if offline { return try await local() }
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
        if await OfflineStore.shared.isOffline(api: self) { return nil }
        do { return try await fetch() }
        catch {
            guard session.managedConnection, session.storageID != nil, !Task.isCancelled, HTTPPolicy.needsCheck(error) else { throw error }
            return nil
        }
    }
}

extension RepositoryContext: MetricSyncScope, RecipeSyncScope {
    var userID: String? { session.storageID }
    var cacheEnvironment: String { session.cacheEnvironment }
    var managedConnection: Bool { session.managedConnection }
    var onlineOnly: Self {
        var copy = self
        copy.replaying = true
        return copy
    }
    var metricRemote: MetricRemote { MetricRemote(http: http) }
    var routineRepository: RoutineRepository { RoutineRepository(context: self) }
    var recipeRepository: RecipeRepository { RecipeRepository(context: self) }
    var isOffline: Bool {
        get async {
            if session.isLocalOnly { return true }
            guard !replaying, let events = connection else { return false }
            return await events.isOffline()
        }
    }
}

extension ProductRepository: ProductPublishing {}
extension DiaryRepository: DiaryPublishing {}
extension MetricRemote: MetricSending {}
extension RoutineRepository: RoutineReconciliationReading {}
extension RecipeRepository: RecipePublishing {}
