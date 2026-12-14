import Foundation
import Testing
@testable import ExpCalc

struct FeatureAccessTests {
    @Test func expirationKeepsUserPreferencesButDisablesAllExtras() {
        let boundary = Date(timeIntervalSince1970: 1800000000)
        let saved = FeatureAccess(expert: true, routine: true, expiresAt: boundary)
        #expect(saved.effective(at: boundary.addingTimeInterval(-1)) == saved)
        let restricted = saved.effective(at: boundary)
        #expect(!restricted.fullAccess && !restricted.advancedSearch && !restricted.expert)
        #expect(!restricted.voice && !restricted.barcode && !restricted.weight)
        #expect(!restricted.routine && !restricted.recipes && !restricted.products && !restricted.widgets)
        #expect(saved.expert && saved.advancedSearch)
    }

    @Test func patchChangesOnlyRequestedSettings() throws {
        func encoded(_ change: AccountChange) throws -> [String: Any] {
            try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(change)) as? [String: Any])
        }
        let revoke = try encoded(.processing(false))
        #expect(revoke.count == 1 && revoke["personalDataAccepted"] as? Bool == false)
        let unlink = try encoded(.telegram(nil))
        #expect(unlink.count == 1 && unlink["telegramUsername"] is NSNull)
    }
}

extension FeatureAccessTests {
    @Test func remindersChangeOnlyAtThresholds() {
        let end = Date(timeIntervalSince1970: 1800000000)
        func marker(_ days: Double) -> String {
            TrialReminder(end: end, now: end.addingTimeInterval(-days * 86400)).marker
        }
        #expect(marker(30) == marker(15.1))
        for days: Double in [15, 7, 3, 1] {
            #expect(marker(days + 0.01) != marker(days))
            #expect(marker(days) == marker(days - 0.5))
        }
        #expect(marker(1) == marker(0))
    }

    @Test func telegramLinksMustOpenTheSameBotAndStartPayload() {
        let url = URL(string: "https://t.me/expotion_bot?start=test")!
        func valid(_ query: String) -> Bool {
            TelegramLink(deepLink: URL(string: "tg://resolve?domain=" + query)!, url: url).isValid
        }
        #expect(valid("expotion_bot&start=test"))
        #expect(!valid("expotion_bot&start=other"))
        #expect(!valid("other_bot&start=test"))
    }
}

extension FeatureAccessTests {
    @MainActor @Test func guestTrialWorksBeforeProfileLoadsAndSurvivesOfflineRestart() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let offline = HTTPConnectionEvents(isOffline: { true }, failed: { _, _ in })
        let api = APIClient(context: RepositoryContext(session: HTTPSession(), connection: offline))
        let start = Date.now
        let account = AccountSettings(api: api, defaults: defaults, now: start)
        let end = try #require(account.preferences.expiresAt)
        #expect(end == start.addingTimeInterval(30 * 86400))
        #expect(account.info == nil)
        account.dismissTrial(TrialReminder(end: end, now: start).marker)
        account.set(\.widgets, false)
        await account.refresh()
        #expect(account.unavailable)
        let relaunched = AccountSettings(api: api, defaults: defaults, now: start.addingTimeInterval(86400))
        #expect(relaunched.preferences.expiresAt == end)
        #expect(!relaunched.preferences.widgets)
        let reminder = TrialReminder(end: end, now: relaunched.reminderDate)
        #expect(reminder.days == 29)
        #expect(relaunched.preferences.dismissedTrial == reminder.marker)
        #expect(!relaunched.preferences.effective(at: end).fullAccess)
    }

    @Test func widgetPreferencesAreBackwardCompatible() throws {
        let old = Data(#"{"expert":true,"weight":false,"routine":true,"voice":true,"barcode":true,"products":true,"recipes":true,"fullAccess":true}"#.utf8)
        let access = try JSONDecoder().decode(FeatureAccess.self, from: old)
        #expect(access.widgets && access.expert && !access.weight)
    }

    @MainActor @Test func serverExpiryRetainsDismissalUntilNextReminderAndVerifiedAccessIsCached() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let api = APIClient(userID: UUID().uuidString)
        let start = Date(timeIntervalSince1970: 1800000000)
        let end = start.addingTimeInterval(30 * 86400)
        let marker = TrialReminder(end: end, now: start).marker
        var preferences = FeatureAccess(dismissedTrial: marker, expiresAt: end)
        func profile(_ days: Int, verified: Bool) -> AccountInfo {
            AccountInfo(nickname: "Test", telegramUsername: nil,
                        trialEndsAt: start.addingTimeInterval(Double(days) * 86400).ISO8601Format(),
                        telegramVerified: verified, termsAccepted: true, personalDataAccepted: true, fullAccess: true)
        }
        preferences.applyMembership(profile(29, verified: false), now: start)
        let adjusted = try #require(preferences.expiresAt)
        #expect(preferences.dismissedTrial == TrialReminder(end: adjusted, now: start).marker)
        preferences.applyMembership(profile(15, verified: false), now: start)
        let milestone = try #require(preferences.expiresAt)
        #expect(preferences.dismissedTrial != TrialReminder(end: milestone, now: start).marker)
        preferences.applyMembership(profile(15, verified: true), now: start)
        let scope = AccountSettings(api: api, defaults: defaults, now: start).scope
        defaults.set(try JSONEncoder().encode(preferences), forKey: "expotion.features." + scope)
        let restored = AccountSettings(api: api, defaults: defaults, now: end)
        #expect(restored.preferences.expiresAt == nil)
        #expect(restored.preferences.effective(at: end).fullAccess)
    }
}
