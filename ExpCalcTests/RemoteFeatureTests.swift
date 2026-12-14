import Foundation
import Testing
@testable import ExpCalc

struct RemoteFeatureTests {
    @MainActor @Test func analyticsRequiresExplicitConsentAndRevocationClearsIt() async throws {
        let suite = UUID().uuidString
        let store = try #require(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let api = SimulatorFixtures.api.authenticated(AuthSession(user: User(id: suite, email: "fixture@example.invalid"), sessionToken: "fixture"))
        let settings = AccountSettings(api: api, defaults: store)
        settings.setAnalytics(true)
        #expect(!settings.analyticsEnabled)
        await settings.refresh()
        #expect(!settings.analyticsEnabled)
        settings.setAnalytics(true)
        #expect(settings.analyticsEnabled)
        #expect(AccountSettings(api: api, defaults: store).analyticsEnabled)
        #expect(!AccountSettings(api: APIClient(userID: "different"), defaults: store).analyticsEnabled)
        let revoked = await settings.save(.processing(false))
        #expect(revoked)
        #expect(!settings.analyticsEnabled)
        #expect(!AccountSettings(api: api, defaults: store).analyticsEnabled)
        _ = await settings.save(.processing(true))
        #expect(!settings.analyticsEnabled)
    }

    @Test func defaultsAndMalformedValues() {
        let baseline = RemoteFeatureValues()
        #expect(baseline.voiceEnabled && baseline.telegramBannerEnabled)
        #expect(baseline.voiceDailyLimit == 0)
        for bad in ["", "invalid", "-1", "3.2", String(repeating: "9", count: 40)] {
            #expect(RemoteFeatureValues { _ in bad } == baseline)
        }
    }

    @Test func independentFlags() {
        let flags = ["voice_enabled": "false", "voice_daily_limit": "4", "telegram_banner_enabled": "0"]
        let values = RemoteFeatureValues { flags[$0] }
        #expect(!values.voiceEnabled && !values.telegramBannerEnabled)
        #expect(values.voiceDailyLimit == 4)
        let limited = RemoteFeatureValues { $0 == "voice_daily_limit" ? "1" : nil }
        #expect(limited.voiceEnabled && limited.telegramBannerEnabled && limited.voiceDailyLimit == 1)
    }
}
