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

    @Test func deletingAccountReplacesCredentialsAndErasesOnlyItsLocalData() async throws {
        try await isolated { make, defaults in
            let session = make()
            await session.start()
            let guestRevision = session.revision
            try await session.verify("delete-success@example.invalid", "012345")
            let client = try #require(session.current)
            let id = try #require(client.userID)
            let keys = WaterKeys(userID: id)
            let day = keys.entries(dayKey: "2026-01-03")
            let other = WaterKeys(userID: id + "-other").goal
            let features = "expotion.features.\(client.cacheEnvironment).\(id)"
            defaults.set(1500, forKey: keys.goal)
            defaults.set(2000, forKey: other)
            defaults.set(Data(), forKey: day)
            defaults.set(true, forKey: features)

            await #expect(throws: APIError.invalidRequest) {
                try await session.deleteAccount(expectedRevision: guestRevision)
            }
            #expect(session.userID == id)
            try await session.deleteAccount(expectedRevision: session.revision)
            let replacement = try #require(session.userID)
            #expect(replacement != id)
            #expect(session.account == nil)
            #expect(defaults.object(forKey: keys.goal) == nil)
            #expect(defaults.object(forKey: day) == nil)
            #expect(defaults.object(forKey: features) == nil)
            #expect(defaults.integer(forKey: other) == 2000)
            #expect(defaults.string(forKey: "expcalc.email") == nil)
            #expect(defaults.string(forKey: "expcalc.userID") == nil)
            #expect(DiarySession.storedAuth(defaults: defaults, production: false)?.user.id == replacement)
            let resumed = make()
            await resumed.start()
            #expect(resumed.userID == replacement)
            #expect(resumed.pendingLogin == nil)
        }
    }

    @Test func failedDeletionKeepsTheOriginalDiary() async throws {
        try await isolated { make, defaults in
            let session = make()
            await session.start()
            try await session.verify("delete-failure@example.invalid", "012345")
            let id = try #require(session.userID)
            let key = WaterKeys(userID: id).goal
            defaults.set(1700, forKey: key)
            do {
                try await session.deleteAccount(expectedRevision: session.revision)
                Issue.record("Deletion must be confirmed by the server")
            } catch APIError.failed(status: 503, message: _) {}
            #expect(session.userID == id)
            #expect(defaults.integer(forKey: key) == 1700)
            let resumed = make()
            await resumed.start()
            #expect(resumed.userID == id)
            #expect(resumed.account?.email == "delete-failure@example.invalid")
        }
    }

    @Test func deletingGuestDiscardsQueuedMutationsAndPendingLogin() async throws {
        try await isolated { make, _ in
            let session = make()
            await session.start()
            let client = try #require(session.current)
            _ = try await session.request("guest-removal@example.invalid")
            var queue = FoodMutationQueue()
            queue.ids["pending"] = "obsolete"
            try await OfflineStore.shared.save(queue, client)
            let storage = AccountStorage(userID: try #require(client.userID), environment: client.cacheEnvironment)
            let file = storage.file("offline-food", in: .applicationSupportDirectory)
            #expect(FileManager.default.fileExists(atPath: file.path))
            try await session.deleteAccount(expectedRevision: session.revision)
            #expect(!FileManager.default.fileExists(atPath: file.path))
            // A response from a sync started before deletion must not recreate this queue.
            await #expect(throws: CancellationError.self) {
                try await OfflineStore.shared.save(FoodMutationQueue(), client)
            }
            let resumed = make()
            await resumed.start()
            #expect(resumed.account == nil)
            #expect(resumed.pendingLogin == nil)
            #expect(resumed.userID != client.userID)
            #expect(resumed.userID == session.userID)
        }
    }

    @Test func interruptedDeletionResumesCleanupBeforeOpeningGuest() async throws {
        try await isolated { make, defaults in
            let owner = UUID().uuidString
            let persistence = SessionPersistence(defaults: defaults, production: false)
            var replacement = StoredDiarySession.newGuest()
            replacement.deletedOwner = owner
            try persistence.save(replacement)
            let key = WaterKeys(userID: owner).goal
            defaults.set(1500, forKey: key)
            let resumed = make()
            await resumed.start()
            #expect(resumed.userID != nil)
            #expect(resumed.account == nil)
            #expect(defaults.object(forKey: key) == nil)
            #expect(try persistence.load()?.deletedOwner == nil)
            #expect(try persistence.load()?.guestToken == replacement.guestToken)
        }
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

extension DiarySessionTests {
    @Test func telegramReturnRequiresExactSchemeAndOneCode() throws {
        let router = TelegramLogin()
        let code = String(repeating: "A", count: 43)
        let url = try #require(URL(string: "expotion-dev://telegram-login?code=" + code))
        for raw in ["expotion://telegram-login?code=" + code, url.absoluteString + "&code=" + code,
                    url.absoluteString + "#extra", "expotion-dev://telegram-login?code=short"] {
            #expect(!router.open(try #require(URL(string: raw))))
        }
        #expect(router.open(url))
        #expect(router.take() == code)
        #expect(router.take() == nil)
    }

    @Test func telegramGuestMergeSurvivesRestartAndLostResponse() async throws {
        for mode in ["A", "R"] {
            try await isolated { make, defaults in
                let session = make()
                await session.start()
                let source = try #require(session.userID)
                let day = "2026-12-14"
                let guest = WaterKeys(userID: source).entries(dayKey: day)
                let account = WaterKeys(userID: "fixture-account").entries(dayKey: day)
                let existing = WaterEntry(milliliters: 500, hour: 10, minute: 5)
                let new = WaterEntry(milliliters: 250, hour: 11, minute: 5)
                defaults.set(try JSONEncoder().encode([existing]), forKey: account)
                defaults.set(try JSONEncoder().encode([new]), forKey: guest)
                await session.verifyTelegram(String(repeating: mode, count: 43))
                if mode == "A" { #expect(session.account?.id == "fixture-account") }
                let resumed = make()
                await resumed.start()
                #expect(resumed.account?.id == "fixture-account")
                #expect(!resumed.canRetryGuest)
                let reopened = make()
                await reopened.start()
                #expect(reopened.userID == "fixture-account")
                let data = try #require(defaults.data(forKey: account))
                let drinks = try JSONDecoder().decode([WaterEntry].self, from: data)
                #expect(drinks.map(\.id) == [existing.id, new.id])
            }
        }
    }

    @Test func telegramRecoveryKeepsGuestUntilEmailIsConfirmed() async throws {
        try await isolated { make, _ in
            let session = make()
            await session.start()
            let guest = session.userID
            await session.verifyTelegram(String(repeating: "E", count: 43))
            #expect(session.telegramEmailRequired)
            #expect(session.userID == guest)
            #expect(session.current != nil)
            let email = "tg-recovery@example.invalid"
            _ = try await session.request(email)
            let resumed = make()
            await resumed.start()
            #expect(resumed.telegramEmailRequired)
            await #expect(throws: APIError.self) {
                try await resumed.verify("wrong@example.invalid", "012345")
            }
            #expect(resumed.userID == guest)
            try await resumed.verify(email, "012345")
            #expect(resumed.account?.email == email)
            #expect(!resumed.telegramEmailRequired)
            let again = make()
            await again.start()
            #expect(again.account?.email == email)
        }
    }

    @Test func telegramConflictAndLinkKeepOriginalSession() async throws {
        try await isolated { make, _ in
            let session = make()
            await session.start()
            let revision = session.revision
            for mode in ["X", "L"] {
                await session.verifyTelegram(String(repeating: mode, count: 43))
                #expect(session.revision == revision)
                #expect(session.telegramNotice != nil)
                #expect(session.current != nil)
            }
            try await session.verify("qa@example.invalid", "012345")
            let signedIn = session.revision
            await session.verifyTelegram(String(repeating: "L", count: 43))
            #expect(session.revision == signedIn)
            #expect(session.account?.email == "qa@example.invalid")
        }
    }

    @Test func telegramRestoresLinkedGuestAndRenewsIt() async throws {
        try await isolated { make, _ in
            let session = make()
            await session.start()
            await session.verifyTelegram(String(repeating: "G", count: 43))
            #expect(session.account == nil)
            #expect(session.userID == "guest-abcdef012345")
            let client = try #require(session.current)
            try await client.authRepository.logout()
            let resumed = make()
            await resumed.start()
            #expect(resumed.userID == "guest-abcdef012345")
            #expect(resumed.account == nil)
        }
    }
}
