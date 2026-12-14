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
        #expect(!restricted.routine && !restricted.recipes && !restricted.products)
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
