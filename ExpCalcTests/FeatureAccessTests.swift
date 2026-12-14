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
