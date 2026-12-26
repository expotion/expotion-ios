import Foundation

/// Session-scoped composition of repositories. Meal selection belongs to the editor.
struct APIClient: SyncScope {
    static let usesProductionRoutes = HTTPSession.usesProductionRoutes
    static let development = HTTPSession.development

    private var context: RepositoryContext
    var userID: String? { context.userID }
    var cacheEnvironment: String { context.session.cacheEnvironment }
    var managedConnection: Bool { context.session.managedConnection }
    var replaying: Bool { context.replaying }
    var isOffline: Bool { get async { await context.isOffline } }
    var diary: DiaryCache { context.diary }

    init(
        baseURL: URL? = nil,
        userID: String? = nil,
        session: URLSession = .shared,
        routes: APIRoutes? = nil
    ) {
        let session = HTTPSession(baseURL: baseURL, userID: userID, session: session, routes: routes)
        self.init(context: RepositoryContext(session: session, connection: .application(owner: session.userID)))
    }

    init(context: RepositoryContext) {
        self.context = context
    }

    func offlineGuest(_ owner: String) -> APIClient {
        APIClient(context: RepositoryContext(session: context.session.offlineGuest(owner), connection: nil))
    }

    func authenticated(_ auth: AuthSession, guestStorageID: String? = nil, expired: (@Sendable () async -> Void)? = nil) -> APIClient {
        let identity = context.session.authenticated(auth, guestStorageID: guestStorageID, expired: expired)
        return APIClient(context: RepositoryContext(session: identity, connection: context.connection?.scoped(to: identity.storageID)))
    }

    var onlineOnly: APIClient {
        var client = self
        client.context.replaying = true
        return client
    }

    func canResume(_ reads: [APIRequest]) async -> Bool {
        await ConnectionCheck.verifyReads(reads, using: context.http.transport)
    }

    var authRepository: AuthRepository { AuthRepository(http: context.http, userID: context.session.userID) }
    var diaryRepository: DiaryRepository { DiaryRepository(context: context) }
    var productRepository: ProductRepository { ProductRepository(context: context) }
    var weightRepository: WeightRepository { WeightRepository(context: context) }
    var goalsRepository: GoalsRepository { GoalsRepository(context: context) }
    var routineRepository: RoutineRepository { RoutineRepository(context: context) }
    var recipeRepository: RecipeRepository { RecipeRepository(context: context) }
    var voiceRemote: VoiceMealRemote { VoiceMealRemote(http: context.http) }
    var metricRemote: MetricRemote { MetricRemote(http: context.http) }
}

private extension HTTPConnectionEvents {
    static func application(owner: String?) -> Self {
        Self(isOffline: { ConnectionPresenter.shared.isOffline },
             failed: { request, userID in ConnectionPresenter.shared.failed(request, owner: userID) },
             owner: owner)
    }
}
