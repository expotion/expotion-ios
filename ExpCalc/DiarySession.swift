import Foundation
import Observation

@MainActor @Observable
final class DiarySession {
    private struct State: Codable {
        var guestToken: String?
        var auth: AuthSession?
        var verifyingEmail: String?
        var waterSource: String?
    }

    struct PendingLogin: Codable, Equatable {
        let email: String
        let expiresAt: Date
        let resendAt: Date
    }

    private let pendingVault: SessionVault
    private(set) var pendingLogin: PendingLogin?
    private let defaults: UserDefaults
    private let prefix: String
    private let vault: SessionVault
    private let api: APIClient
    private var tracker: APIClient?
    private var state = State() {
        didSet {
            guard oldValue.auth?.sessionToken != state.auth?.sessionToken else { return }
            revision = UUID()
            tracker = state.auth.map { auth in
                api.authenticated(auth) { [weak self] in await self?.expired(auth) }
            }
        }
    }

    // Widget writes run in the app process, including after a cold launch.
    static func storedAuth(defaults: UserDefaults = .standard, production: Bool = APIClient.usesProductionRoutes) -> AuthSession? {
        let prefix = production ? "expcalc.production" : "expcalc"
        guard let installation = defaults.string(forKey: prefix + ".installation"),
              let data = try? SessionVault(service: prefix + ".session." + installation).load(),
              let saved = try? JSONDecoder().decode(State.self, from: data),
              saved.waterSource == nil else { return nil }
        return saved.auth
    }
    private var loading = false
    private(set) var revision = UUID()
    private(set) var recovery = false
    private(set) var failure: String?
    private(set) var loginEmail = ""
    var canRetryGuest: Bool { state.guestToken != nil }
    var account: User? { state.guestToken == nil ? state.auth?.user : nil }
    var userID: String? { recovery || failure != nil ? nil : state.auth?.user.id }
    var current: APIClient? {
        userID == nil ? nil : tracker
    }

    init(api: APIClient = APIClient(), defaults: UserDefaults = .standard,
         production: Bool = APIClient.usesProductionRoutes) {
        self.api = api
        self.defaults = defaults
        prefix = production ? "expcalc.production" : "expcalc"
        // A fresh install must never pick up a previous installation's guest.
        let key = prefix + ".installation"
        let installation = defaults.string(forKey: key) ?? UUID().uuidString
        defaults.set(installation, forKey: key)
        pendingVault = SessionVault(service: prefix + ".login." + installation)
        vault = SessionVault(service: prefix + ".session." + installation)
    }

    private func persist(_ next: State) throws {
        try vault.save(JSONEncoder().encode(next))
        state = next
    }

    func start() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        failure = nil
        do {
            if let saved = try pendingVault.load() {
                pendingLogin = try? JSONDecoder().decode(PendingLogin.self, from: saved)
            }
            if let data = try vault.load() {
                state = try JSONDecoder().decode(State.self, from: data)
            } else if let id = defaults.string(forKey: prefix + ".userID"), !id.isEmpty {
                // Older builds stored a public identifier, never a server session.
                loginEmail = defaults.string(forKey: prefix + ".email") ?? ""
                recovery = true
                return
            } else {
                var rng = SystemRandomNumberGenerator()
                let token = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max, using: &rng)) }.joined()
                try persist(State(guestToken: token))
            }
            if state.waterSource != nil { try finishTransfer() }
            if state.verifyingEmail != nil {
                try await openGuest()
            } else if let auth = state.auth {
                do {
                    _ = try await api.authenticated(auth).currentUser()
                    if state.guestToken == nil && pendingLogin != nil { cancelLogin() }
                } catch APIError.failed(status: 401, message: _) {
                    try await renew(auth)
                } catch APIError.invalidResponse {
                    throw APIError.invalidResponse
                } catch {
                    // A temporary network error must not discard the stored session.
                }
            } else {
                try await openGuest()
            }
        } catch {
            failure = "Не удалось открыть дневник. Попробуйте ещё раз."
        }
    }

    private func openGuest() async throws {
        guard let token = state.guestToken else { throw APIError.invalidRequest }
        do {
            let auth = try await api.guest(token: token)
            guard state.guestToken == token, state.auth == nil || state.auth?.user.id == auth.user.id else {
                throw APIError.invalidResponse
            }
            try persist(State(guestToken: token, auth: auth))
            recovery = false
        } catch APIError.failed(status: 409, message: _) {
            loginEmail = state.verifyingEmail ?? ""
            recovery = true
        }
    }

    private func expired(_ auth: AuthSession) async {
        guard !loading, state.auth?.sessionToken == auth.sessionToken, state.verifyingEmail == nil else { return }
        loading = true
        defer { loading = false }
        do { try await renew(auth) }
        catch { failure = "Не удалось обновить сеанс. Попробуйте ещё раз." }
    }

    private func renew(_ auth: AuthSession) async throws {
        guard state.auth?.sessionToken == auth.sessionToken else { return }
        if state.guestToken != nil {
            recovery = true
            try await openGuest()
        } else {
            loginEmail = auth.user.email
            recovery = true
        }
    }

    func request(_ email: String) async throws -> Int {
        let retry = try await api.requestCode(email: email)
        try Task.checkCancellation()
        let sent = Date.now
        let pending = PendingLogin(email: email, expiresAt: sent.addingTimeInterval(600),
                                   resendAt: sent.addingTimeInterval(TimeInterval(retry)))
        try pendingVault.save(JSONEncoder().encode(pending))
        pendingLogin = pending
        return retry
    }

    func cancelLogin() {
        pendingLogin = nil
        try? pendingVault.clear()
    }

    func verify(_ email: String, _ code: String) async throws {
        let before = state
        if before.guestToken != nil {
            if let client = current, await OfflineStore.shared.pendingCount(api: client) > 0 {
                await OfflineStore.shared.sync(api: client)
                guard await OfflineStore.shared.pendingCount(api: client) == 0 else {
                    throw APIError.failed(status: 409, message: "Дождитесь синхронизации дневника перед входом.")
                }
            }
            if let id = before.auth?.user.id, !recovery, defaults === UserDefaults.standard {
                await HomeActionsHandler.flushMarks(userID: id)
                if HomeData.load()?.pendingMarks?.isEmpty == false {
                    throw APIError.failed(status: 503, message: "Не удалось сохранить отметки рутины. Повторите вход.")
                }
            }
            // Recover from a lost response with the same guest and a fresh code.
            var pending = before
            pending.verifyingEmail = before.verifyingEmail ?? email
            try persist(pending)
        }
        let auth: AuthSession
        do {
            let client = before.guestToken != nil ? before.auth.map { api.authenticated($0) } ?? api : api
            auth = try await client.verify(email: email, code: code, guestToken: before.guestToken)
        } catch {
            if before.guestToken != nil {
                switch error {
                case is EmailRateLimit, APIError.failed(status: 400, message: _), APIError.failed(status: 426, message: _):
                    try persist(before)
                case APIError.failed(status: 401, message: _):
                    try await openGuest()
                default:
                    loginEmail = state.verifyingEmail ?? email
                    recovery = true
                }
            }
            throw error
        }
        do {
            try persist(State(auth: auth, waterSource: before.guestToken == nil ? nil : before.auth?.user.id))
            try finishTransfer()
        } catch {
            recovery = true
            failure = "Не удалось завершить перенос. Повторите загрузку дневника."
            throw error
        }
    }

    private func finishTransfer() throws {
        guard let user = state.auth?.user else { throw APIError.invalidResponse }
        cancelLogin()
        if let source = state.waterSource {
            try DiaryCache.mergeGuest(guestID: source, userID: user.id, environment: api.cacheEnvironment)
            try GuestWater.merge(guestID: source, userID: user.id, defaults: defaults)
            try persist(State(auth: state.auth))
        }
        if defaults === UserDefaults.standard && defaults.string(forKey: prefix + ".userID") != user.id {
            ProductSearchCache.shared.clear()
            NutritionSurfaces().signOut()
            defaults.set(false, forKey: "expcalc.nutritionActivity.enabled")
        }
        defaults.set(user.email, forKey: prefix + ".email")
        defaults.set(user.id, forKey: prefix + ".userID")
        loginEmail = ""
        recovery = false
        failure = nil
    }

    @discardableResult
    func logout() -> Task<Void, Never>? {
        guard state.guestToken == nil else { return nil }
        let old = state.auth
        do { try vault.clear() }
        catch {
            failure = "Не удалось завершить сеанс."
            return nil
        }
        cancelLogin()
        defaults.removeObject(forKey: prefix + ".userID")
        defaults.removeObject(forKey: prefix + ".email")
        state = State()
        revision = UUID()
        loginEmail = ""
        recovery = false
        failure = nil
        loading = false
        // Never block the guest UI on the old account's network request.
        return Task {
            async let revoke: Void? = revokeSession(old)
            await start()
            _ = await revoke
        }
    }

    private func revokeSession(_ previous: AuthSession?) async -> Void? {
        guard let previous else { return nil }
        return try? await api.authenticated(previous).logout()
    }
}
