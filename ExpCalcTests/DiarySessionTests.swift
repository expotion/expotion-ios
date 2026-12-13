import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct DiarySessionTests {
    private func isolated(_ test: @MainActor (@MainActor () -> DiarySession, UserDefaults) async throws -> Void) async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            if let key = defaults.string(forKey: "expcalc.installation") {
                try? SessionVault(service: "expcalc.session." + key).clear()
                try? SessionVault(service: "expcalc.login." + key).clear()
            }
            defaults.removePersistentDomain(forName: suite)
        }
        try await test({ DiarySession(api: SimulatorFixtures.api, defaults: defaults, production: false) }, defaults)
    }

    @Test func codeChallengeRestoresOriginalDeadlines() async throws {
        try await isolated { make, _ in
            let first = make()
            await first.start()
            let email = "restore@example.invalid"
            _ = try await first.request(email)
            let pending = try #require(first.pendingLogin)
            #expect(pending.email == email)
            #expect(pending.expiresAt.timeIntervalSince(pending.resendAt) == 540)
            let second = make()
            await second.start()
            #expect(second.pendingLogin == pending)
            try await second.verify(email, "012345")
            let third = make()
            await third.start()
            #expect(third.pendingLogin == nil)
            #expect(third.account?.email == email)
        }
    }

    @Test func consentsPrecedeGuestTransfer() async throws {
        try await isolated { make, _ in
            let session = make()
            await session.start()
            let guest = try #require(session.userID)
            let email = "consent@example.invalid"
            let required = try await session.requiredConsents(email)
            #expect(required == EmailConsents(terms: "v1", personalData: "v2"))
            do {
                _ = try await session.request(email)
                Issue.record("Missing consents")
            } catch APIError.failed(status: 409, message: _) {}
            #expect(session.pendingLogin == nil)
            _ = try await session.request(email, required)
            let resumed = make()
            await resumed.start()
            #expect(resumed.userID == guest)
            #expect(resumed.pendingLogin?.consents == required)
            try await resumed.verify(email, "012345")
            #expect(resumed.account?.email == email)
            #expect(resumed.pendingLogin == nil)
            #expect(try await resumed.requiredConsents(email) == EmailConsents())
        }
    }

    @Test func guestRestartAndRepeatLogin() async throws {
        try await isolated { make, defaults in
            let first = make()
            await first.start()
            let guest = try #require(first.userID)
            #expect(first.account == nil)
            #expect(DiarySession.storedAuth(defaults: defaults, production: false)?.user.id == guest)
            #expect(first.current?.diary === first.current?.diary)
            let session = make()
            await session.start()
            #expect(session.userID == guest)
            let email = "qa@example.invalid"
            #expect(try await session.request(email) == 60)
            do {
                try await session.verify(email, "123456")
                Issue.record("Invalid code accepted")
            } catch APIError.failed(status: 400, message: _) {}
            #expect(session.userID == guest)
            try await session.verify(email, "012345")
            #expect(session.account?.email == email)
            let account = make()
            await account.start()
            #expect(account.account == session.account)
            let previous = try #require(account.current)
            let transition = try #require(account.logout())
            #expect(account.account == nil)
            #expect(account.current == nil)
            #expect(DiarySession.storedAuth(defaults: defaults, production: false) == nil)
            #expect(account.loginEmail.isEmpty)
            await transition.value
            do {
                _ = try await previous.authRepository.currentUser()
                Issue.record("Session was not revoked")
            } catch APIError.failed(status: 401, message: _) {}
            #expect(account.current != nil)
            #expect(account.userID != guest)
            #expect(defaults.string(forKey: "expcalc.userID") == nil)
            try await account.verify(email, "012345")
            #expect(account.account == session.account)
        }
    }

    @Test func lostResponseRequiresSameAccount() async throws {
        try await isolated { make, _ in
            let session = make()
            await session.start()
            do {
                try await session.verify("lost@example.invalid", "012345")
                Issue.record("Expected lost response")
            } catch is URLError {}
            let resumed = make()
            await resumed.start()
            #expect(resumed.recovery)
            #expect(resumed.userID == nil)
            do {
                try await resumed.verify("other@example.invalid", "012345")
                Issue.record("Wrong owner")
            } catch APIError.failed(status: 409, message: _) {}
            try await resumed.verify("lost@example.invalid", "012345")
            #expect(resumed.account?.email == "lost@example.invalid")
        }
    }

    @Test func upgradeRequiredLeavesGuestIntact() async throws {
        try await isolated { make, _ in
            let session = make()
            await session.start()
            let id = try #require(session.userID)
            do {
                try await session.verify("upgrade@example.invalid", "012345")
                Issue.record("Expected upgrade error")
            } catch APIError.failed(status: 426, let message) {
                #expect(message.contains("Обновите"))
            }
            #expect(session.userID == id)
            let resumed = make()
            await resumed.start()
            #expect(resumed.userID == id)
            #expect(!resumed.recovery)
        }
    }

    @Test func expiredGuestKeepsDiaryAndExpiredAccountRequiresEmail() async throws {
        try await isolated { make, _ in
            let session = make()
            await session.start()
            let guest = try #require(session.current)
            try await guest.authRepository.logout()
            let resumed = make()
            await resumed.start()
            #expect(resumed.userID == guest.userID)
            let renewed = try #require(resumed.current)
            #expect(try await renewed.authRepository.currentUser().id == guest.userID)
            try await resumed.verify("qa@example.invalid", "012345")
            let account = try #require(resumed.current)
            try await account.authRepository.logout()
            try await account.authRepository.logout()
            let expired = make()
            await expired.start()
            #expect(expired.recovery)
            #expect(expired.current == nil)
            #expect(expired.loginEmail == "qa@example.invalid")
            try await expired.verify(expired.loginEmail, "012345")
            #expect(expired.userID == account.userID)
        }
    }

    @Test func rejectsUnknownOriginBeforeSending() async throws {
        let api = APIClient(baseURL: URL(string: "https://not-expotion.invalid")!)
        let auth = AuthSession(user: User(id: "fixture", email: "qa@example.invalid"), sessionToken: "fixture")
        do {
            _ = try await api.authenticated(auth).authRepository.currentUser()
            Issue.record("Unexpected route")
        } catch APIError.invalidRequest {}
    }

    @Test func existingAccountAndThrottle() async throws {
        try await isolated { make, defaults in
            defaults.set("fixture-account", forKey: "expcalc.userID")
            defaults.set("saved@example.invalid", forKey: "expcalc.email")
            let session = make()
            await session.start()
            #expect(session.userID == nil)
            #expect(session.recovery)
            #expect(session.loginEmail == "saved@example.invalid")
            #expect(defaults.string(forKey: "expcalc.userID") == "fixture-account")
            try await session.verify(session.loginEmail, "012345")
            #expect(session.userID == "fixture-account")
            let restored = make()
            await restored.start()
            #expect(restored.account?.email == "saved@example.invalid")
            let api = try #require(restored.current)
            #expect(try await api.authRepository.currentUser().id == "fixture-account")
            _ = try await api.diaryRepository.entries(date: DiaryDay.key(.now))
            do {
                _ = try await session.request("limited@example.invalid")
                Issue.record("Missing throttle")
            } catch let error as EmailRateLimit {
                #expect(error.seconds == 27)
            }
        }
    }
}
