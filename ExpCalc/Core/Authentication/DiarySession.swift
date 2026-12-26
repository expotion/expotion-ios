import Foundation
import Observation

@MainActor @Observable
final class DiarySession {
    typealias PendingLogin = EmailChallenge

    private(set) var pendingLogin: PendingLogin?
    private let persistence: any SessionPersisting
    private let transfer: any GuestDiaryTransferring
    private let api: APIClient
    private var tracker: APIClient?
    private var state = StoredDiarySession() {
        didSet {
            guard oldValue.auth?.sessionToken != state.auth?.sessionToken || oldValue.storageID != state.storageID else { return }
            revision = UUID()
            if let auth = state.auth {
                tracker = api.authenticated(auth, guestStorageID: state.guestStorageID) { [weak self] in await self?.expired(auth) }
            } else {
                tracker = state.storageID.map { api.offlineGuest($0) }
            }
        }
    }

    // Widget writes run in the app process, including after a cold launch.
    static func storedAuth(defaults: UserDefaults = .standard, production: Bool = APIClient.usesProductionRoutes) -> AuthSession? {
        SessionPersistence.storedAuth(defaults: defaults, production: production)
    }

    private var loading = false
    private(set) var telegramBusy = false
    private var telegramEmailCode: String?
    var telegramEmailRequired: Bool { telegramEmailCode != nil }

    func dismissTelegramRecovery() {
        telegramEmailCode = nil
    }
    var telegramNotice: String?
    private var authenticating = false
    private var deleting = false
    private(set) var revision = UUID()
    private(set) var recovery = false
    private(set) var failure: String?
    private(set) var loginEmail = ""
    var canRetryGuest: Bool { state.guestToken != nil }
    var account: User? { state.guestToken == nil ? state.auth?.user : nil }
    var userID: String? { recovery || failure != nil ? nil : state.storageID }
    var current: APIClient? {
        userID == nil ? nil : tracker
    }

    convenience init(api: APIClient = APIClient(), defaults: UserDefaults = .standard,
                     production: Bool = APIClient.usesProductionRoutes) {
        self.init(api: api, persistence: SessionPersistence(defaults: defaults, production: production),
                  transfer: GuestDiaryTransfer(defaults: defaults, environment: api.cacheEnvironment))
    }

    init(api: APIClient, persistence: any SessionPersisting, transfer: any GuestDiaryTransferring) {
        self.api = api
        self.persistence = persistence
        self.transfer = transfer
    }

    private func persist(_ next: StoredDiarySession) throws {
        try persistence.save(next)
        state = next
    }

    func start() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        failure = nil
        do {
            pendingLogin = try persistence.loadChallenge()
            telegramEmailCode = pendingLogin?.telegramCode
            if let saved = try persistence.load() {
                state = saved
            } else if let email = persistence.legacyEmail {
                // Older builds stored a public identifier, never a server session.
                loginEmail = email
                recovery = true
                return
            } else {
                try persist(.newGuest())
            }
            if state.deletedOwner != nil { try await finishDeletion() }
            if state.waterSource != nil { try finishTransfer() }
            if let code = state.telegramCode {
                telegramBusy = true
                defer { telegramBusy = false }
                try await completeTelegram(code)
            }
            if state.verifyingEmail != nil {
                try await openGuest()
            } else if let auth = state.auth {
                do {
                    _ = try await api.authenticated(auth).authRepository.currentUser()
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
            failure = L("Не удалось открыть дневник. Попробуйте ещё раз.")
        }
    }

    // A reachable route alone cannot open a guest diary. Retry with the persisted
    // guest identity, and let an in-flight sign-in finish before reporting success.
    func resumeAfterConnectionFailure() async -> Bool {
        guard !loading else { return false }
        if state.auth == nil, state.guestStorageID != nil, !recovery {
            guard !authenticating, !deleting else { return false }
            loading = true
            defer { loading = false }
            do { try await openGuest() } catch { return false }
            return recovery || (state.auth != nil && current != nil)
        }
        if current == nil && failure != nil { await start() }
        return !loading && failure == nil && ((state.auth != nil && current != nil) || recovery)
    }

    private func openGuest() async throws {
        guard let token = state.guestToken else { throw APIError.invalidRequest }
        do {
            let auth = try await api.authRepository.guest(token: token)
            guard state.guestToken == token, state.auth == nil || state.auth?.user.id == auth.user.id else {
                throw APIError.invalidResponse
            }
            try persist(StoredDiarySession(guestStorageID: state.guestStorageID, guestToken: token, auth: auth))
            recovery = false
            failure = nil
        } catch where HTTPPolicy.needsCheck(error) && !Task.isCancelled && state.guestToken == token &&
            state.auth == nil && state.verifyingEmail == nil && state.telegramCode == nil && state.deletedOwner == nil {
            if state.guestStorageID == nil {
                var guest = state
                guest.guestStorageID = "local:" + UUID().uuidString
                try persist(guest)
            }
        } catch APIError.failed(status: 409, message: _) {
            loginEmail = state.verifyingEmail ?? ""
            recovery = true
        }
    }

    private func expired(_ auth: AuthSession) async {
        guard !loading, !telegramBusy, state.auth?.sessionToken == auth.sessionToken, state.verifyingEmail == nil else { return }
        loading = true
        defer { loading = false }
        do { try await renew(auth) }
        catch { failure = L("Не удалось обновить сеанс. Попробуйте ещё раз.") }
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

    func requiredConsents(_ email: String) async throws -> EmailConsents {
        try await api.authRepository.requiredConsents(email: email)
    }

    func request(_ email: String, _ consents: EmailConsents = .init()) async throws -> Int {
        guard !deleting, !authenticating else { throw APIError.invalidRequest }
        if state.auth == nil, state.guestStorageID != nil, !recovery {
            guard await resumeAfterConnectionFailure() else { throw APIError.noReadyRoute }
        }
        authenticating = true
        defer { authenticating = false }
        let retry = try await api.authRepository.requestCode(email: email, consents: consents)
        try Task.checkCancellation()
        var pending = PendingLogin.issued(to: email, at: .now, retryAfter: retry, consents: consents)
        pending.telegramCode = telegramEmailCode
        try persistence.saveChallenge(pending)
        pendingLogin = pending
        return retry
    }

    func cancelLogin() {
        pendingLogin = nil
        persistence.clearChallenge()
    }

    func verify(_ email: String, _ code: String) async throws {
        guard !deleting, !authenticating else { throw APIError.invalidRequest }
        if state.auth == nil, state.guestStorageID != nil, !recovery {
            guard await resumeAfterConnectionFailure() else { throw APIError.noReadyRoute }
        }
        authenticating = true
        defer { authenticating = false }
        let before = state
        if before.guestToken != nil {
            try await transfer.prepare(client: current, marksOwner: recovery ? nil : before.storageID)
            // Recover from a lost response with the same guest and a fresh code.
            var pending = before
            if let telegramEmailCode {
                pending.telegramCode = telegramEmailCode
            } else {
                pending.verifyingEmail = before.verifyingEmail ?? email
            }
            try persist(pending)
        }
        let auth: AuthSession
        do {
            let client = before.guestToken != nil ? before.auth.map { api.authenticated($0) } ?? api : api
            auth = try await client.authRepository.verify(email: email, code: code, guestToken: before.guestToken, telegramCode: state.telegramCode)
        } catch {
            if let tg = state.telegramCode {
                if case APIError.failed(let status, _) = error, (400..<500).contains(status) {
                    try persist(before)
                } else if error is EmailRateLimit {
                    try persist(before)
                } else {
                    // A lost response can mean the server already merged the guest.
                    do {
                        try await completeTelegram(tg)
                        if state.auth?.user.id != before.auth?.user.id { return }
                    } catch {
                        failure = L("Не удалось завершить вход через Telegram. Повторите загрузку дневника.")
                        throw error
                    }
                }
                throw error
            }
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
            try persist(StoredDiarySession(auth: auth, waterSource: before.guestToken == nil ? nil : before.storageID))
            try finishTransfer()
        } catch {
            recovery = true
            failure = L("Не удалось завершить перенос. Повторите загрузку дневника.")
            throw error
        }
    }

    func verifyTelegram(_ code: String) async {
        guard TelegramLogin.valid(code), !loading, !deleting, !authenticating, !recovery,
              pendingLogin == nil, state.verifyingEmail == nil, state.telegramCode == nil,
              let original = state.auth, let client = current else {
            telegramNotice = L("Повторите проверку из своего профиля.")
            return
        }
        authenticating = true
        telegramBusy = true
        defer { authenticating = false; telegramBusy = false }
        do {
            if state.guestToken != nil {
                try await transfer.prepare(client: client, marksOwner: state.storageID)
            }
            guard state.auth?.sessionToken == original.sessionToken else { throw APIError.invalidRequest }
            var pending = state
            pending.telegramCode = code
            try persist(pending)
            try await completeTelegram(code)
        } catch {
            if state.telegramCode != nil || state.waterSource != nil {
                failure = L("Не удалось завершить вход через Telegram. Повторите загрузку дневника.")
            } else {
                telegramNotice = L("Не удалось подготовить дневник. Дождитесь синхронизации и повторите проверку.")
            }
        }
    }

    // The short-lived callback is stored with its original session in Keychain.
    // Retry that exact pair if the app closed after the server merged the guest.
    private func completeTelegram(_ code: String) async throws {
        guard let original = state.auth else { throw APIError.invalidRequest }
        let result: TelegramVerification
        do {
            result = try await api.authenticated(original).authRepository.verifyTelegram(
                code: code, guestToken: state.guestToken)
        } catch is EmailRateLimit {
            var restored = state
            restored.telegramCode = nil
            try persist(restored)
            telegramNotice = L("Слишком много попыток. Повторите проверку позже.")
            return
        } catch APIError.failed(let status, _) where (400..<500).contains(status) {
            var restored = state
            restored.telegramCode = nil
            try persist(restored)
            telegramNotice = L("Не удалось подтвердить вход. Повторите проверку в разделе «Функции».")
            if status == 401 { try await renew(original) }
            return
        }
        switch result {
        case .requiresEmailVerification:
            var restored = state
            restored.telegramCode = nil
            try persist(restored)
            telegramEmailCode = state.guestToken == nil ? nil : code
            telegramNotice = L("Для восстановления прежнего дневника введите почту, с которой входили в Expotion, и подтвердите код из письма.")
        case .linked:
            var linked = state
            linked.telegramCode = nil
            try persist(linked)
            telegramNotice = L("Telegram привязан.")
            NotificationCenter.default.post(name: .telegramAccountLinked, object: nil)
        case let .signedIn(auth, token):
            guard state.guestToken != nil, auth.user.id != original.user.id else { throw APIError.invalidResponse }
            try persist(StoredDiarySession(guestToken: token, auth: auth, waterSource: state.storageID))
            try finishTransfer()
        }
    }

    private func finishTransfer() throws {
        guard let user = state.auth?.user else { throw APIError.invalidResponse }
        dismissTelegramRecovery()
        cancelLogin()
        if let source = state.waterSource {
            try transfer.merge(from: source, to: user.id)
            try persist(StoredDiarySession(guestToken: state.guestToken, auth: state.auth))
        }
        if persistence.accountChanged(to: user) { transfer.resetSurfaces() }
        if state.guestToken == nil { persistence.remember(user) }
        else { persistence.forgetIdentity() }
        loginEmail = ""
        recovery = false
        failure = nil
    }

    func deleteAccount(expectedRevision: UUID) async throws {
        guard !loading, !deleting, !authenticating, revision == expectedRevision, let client = current,
              let owner = client.userID, !owner.isEmpty, state.verifyingEmail == nil else {
            throw APIError.invalidRequest
        }
        deleting = true
        loading = true
        defer { deleting = false; loading = false }

        // Do not queue or replay a destructive request on reconnect.
        do {
            try await client.authRepository.deleteAccount()
        } catch APIError.failed(status: 401, let message) {
            // The automatic expiry callback is suppressed while this transition is locked.
            if let auth = state.auth { try await renew(auth) }
            throw APIError.failed(status: 401, message: message)
        }
        guard revision == expectedRevision else { throw APIError.invalidRequest }
        var guest = StoredDiarySession.newGuest()
        guest.deletedOwner = owner
        loginEmail = ""
        recovery = false
        cancelLogin()
        do {
            try persist(guest)
        } catch {
            // Never keep a deleted diary on screen even if the vault became inaccessible.
            state = guest
            try? persistence.clear()
        }
        await client.diary.signOut()
        do {
            try await finishDeletion()
            try await openGuest()
        } catch {
            failure = L("Аккаунт удалён. Повторите открытие нового дневника.")
        }
    }

    private func finishDeletion() async throws {
        guard let owner = state.deletedOwner, state.auth == nil else { throw APIError.invalidRequest }
        persistence.forgetIdentity()
        cancelLogin()
        transfer.resetSurfaces()
        try await transfer.eraseDeletedAccount(userID: owner)
        var guest = state
        guest.deletedOwner = nil
        try persist(guest)
    }

    @discardableResult
    func logout() -> Task<Void, Never>? {
        guard !deleting, !telegramBusy, state.guestToken == nil else { return nil }
        let old = state.auth
        do { try persistence.clear() }
        catch {
            failure = L("Не удалось завершить сеанс.")
            return nil
        }
        cancelLogin()
        state = StoredDiarySession()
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
        return try? await api.authenticated(previous).authRepository.logout()
    }
}
