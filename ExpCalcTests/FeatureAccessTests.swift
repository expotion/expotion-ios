import Foundation
import Testing
@testable import ExpCalc

struct FeatureAccessTests {
    @MainActor @Test func waterPreferenceGatesShortcutsAndSurvivesRelaunch() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let api = APIClient(context: RepositoryContext(session: HTTPSession(), connection: nil))
        let account = AccountSettings(api: api, defaults: defaults)
        let navigation = TrackerCoordinator()
        #expect(account.preferences.water)
        navigation.open(.init(shortcut: .water), features: account.preferences)
        #expect(navigation.isWaterDetailOpen)
        account.set(\.water, false)
        navigation.reconcile(features: account.preferences)
        #expect(!navigation.isWaterDetailOpen)
        let restored = AccountSettings(api: api, defaults: defaults)
        #expect(!restored.preferences.water)
        navigation.open(.init(shortcut: .water), features: restored.preferences)
        #expect(!navigation.isWaterDetailOpen)
        restored.set(\.water, true)
        #expect(restored.preferences.water)
        #expect(!FeatureAccess(fullAccess: false).water)
    }

    @MainActor @Test func aiPermissionIsLocalAndRevocable() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let api = APIClient(context: RepositoryContext(session: HTTPSession(), connection: nil))
        let account = AccountSettings(api: api, defaults: defaults)
        #expect(!account.aiSharingAllowed)
        account.setAISharing(true)
        let restored = AccountSettings(api: api, defaults: defaults)
        #expect(restored.aiSharingAllowed)
        #expect(!restored.analyticsEnabled)
        restored.setAISharing(false)
        #expect(!AccountSettings(api: api, defaults: defaults).aiSharingAllowed)
    }

    @MainActor @Test func remoteVoiceRestrictionIsReversibleAndCannotGrantAccess() {
        let now = Date.now
        var preferences = FeatureAccess()
        let access = preferences.effective(at: now, voiceEnabled: false)
        #expect(!access.voice && access.fullAccess && access.barcode && access.widgets)
        let navigation = TrackerCoordinator()
        navigation.open(.init(shortcut: .voice), features: access)
        #expect(navigation.sheet == nil)
        navigation.selectAction(.voice, day: now, features: preferences.effective(at: now, voiceEnabled: true))
        #expect(navigation.sheet != nil)
        navigation.reconcile(features: access)
        #expect(navigation.sheet == nil)
        #expect(preferences.voice)
        preferences.voice = false
        #expect(!preferences.effective(at: now, voiceEnabled: true).voice)
        preferences.voice = true
        preferences.fullAccess = false
        #expect(!preferences.effective(at: now, voiceEnabled: true).voice)
    }

    @Test func remoteBannerRestrictionRespectsDismissalAndReminderThresholds() {
        let end = Date(timeIntervalSince1970: 1800000000)
        let current = TrialReminder(end: end, now: end.addingTimeInterval(-30 * 86400))
        let next = TrialReminder(end: end, now: end.addingTimeInterval(-15 * 86400))
        for dismissible in [true, false] {
            #expect(!current.isVisible(bannerEnabled: false, dismissible: dismissible, dismissedMarker: nil))
            #expect(current.isVisible(bannerEnabled: true, dismissible: dismissible, dismissedMarker: nil))
            #expect(next.isVisible(bannerEnabled: true, dismissible: dismissible, dismissedMarker: current.marker))
        }
        #expect(!current.isVisible(bannerEnabled: true, dismissible: true, dismissedMarker: current.marker))
        #expect(current.isVisible(bannerEnabled: true, dismissible: false, dismissedMarker: current.marker))
    }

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

extension FeatureAccessTests {
    @MainActor @Test func unsubscribeRestoresExactServerBalanceAcrossCyclesAndOfflineLaunch() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let offline = HTTPConnectionEvents(isOffline: { true }, failed: { _, _ in })
        let api = APIClient(context: RepositoryContext(session: HTTPSession(), connection: offline))
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let key = "expotion.features." + AccountSettings(api: api, defaults: defaults, now: now).scope
        var access = FeatureAccess()
        func response(member: Bool, seconds: TimeInterval) -> AccountInfo {
            AccountInfo(nickname: "Test", telegramUsername: nil,
                        trialEndsAt: now.addingTimeInterval(seconds).ISO8601Format(),
                        telegramVerified: member, termsAccepted: true, personalDataAccepted: true,
                        fullAccess: member || seconds > 0)
        }
        for remaining in [7 * 86400 + 45, 45, 0] {
            access.applyMembership(response(member: true, seconds: 0), now: now)
            now.addTimeInterval(60 * 86400)
            #expect(access.expiresAt == nil)
            #expect(access.effective(at: now).fullAccess)
            let seconds = TimeInterval(remaining)
            let end = now.addingTimeInterval(seconds)
            access.applyMembership(response(member: false, seconds: seconds), now: now)
            #expect(access.expiresAt == end)
            #expect(access.dismissedTrial == nil)
            #expect(access.effective(at: now).fullAccess == (remaining > 0))
            #expect(!access.effective(at: end).fullAccess)
            try defaults.set(JSONEncoder().encode(access), forKey: key)
            let restored = AccountSettings(api: api, defaults: defaults, now: now)
            await restored.refresh()
            #expect(restored.preferences.expiresAt == end)
            #expect(!restored.preferences.effective(at: end).fullAccess)
            access.dismissedTrial = TrialReminder(end: end, now: now).marker
            now.addTimeInterval(max(0, seconds - 45))
        }
    }
}
