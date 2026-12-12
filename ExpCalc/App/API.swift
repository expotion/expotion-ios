import Foundation

/// Session-scoped composition of repositories. Meal selection belongs to the editor.
struct APIClient: StorageIdentity {
    static let usesProductionRoutes = HTTPSession.usesProductionRoutes
    static let development = HTTPSession.development

    private var context: RepositoryContext
    var userID: String? { context.session.userID }
    var cacheEnvironment: String { context.session.cacheEnvironment }
    var managedConnection: Bool { context.session.managedConnection }
    var replaying: Bool { context.replaying }
    var isOffline: Bool {
        get async {
            guard !replaying, let events = context.connection else { return false }
            return await events.isOffline()
        }
    }
    var diary: DiaryCache { context.diary }

    init(
        baseURL: URL? = nil,
        userID: String? = nil,
        session: URLSession = .shared,
        routes: APIRoutes? = nil
    ) {
        let session = HTTPSession(baseURL: baseURL, userID: userID, session: session, routes: routes)
        self.init(context: RepositoryContext(session: session, connection: .application))
    }

    init(context: RepositoryContext) {
        self.context = context
    }

    func authenticated(_ auth: AuthSession, expired: (@Sendable () async -> Void)? = nil) -> APIClient {
        let identity = context.session.authenticated(auth, expired: expired)
        return APIClient(context: RepositoryContext(session: identity, connection: context.connection))
    }

    var onlineOnly: APIClient {
        var client = self
        client.context.replaying = true
        return client
    }

    var authRepository: AuthRepository { AuthRepository(http: context.http, userID: userID) }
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
    static let application = HTTPConnectionEvents(
        isOffline: { ConnectionPresenter.shared.isOffline },
        restored: { ConnectionPresenter.shared.restored() },
        failed: { ConnectionPresenter.shared.failed() }
    )
}
