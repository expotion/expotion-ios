import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct VoiceDailyQuotaTests {
    private func isolated(_ test: (UserDefaults) throws -> Void) throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try test(defaults)
    }

    @Test func disabledWinsEvenWithUnlimitedQuota() throws {
        try isolated { store in
            let now = Date.now
            #expect(throws: APIError.self) {
                try VoiceDailyQuota.consume(enabled: false, limit: 0, now: now, defaults: store)
            }
            for _ in 0..<4 {
                try VoiceDailyQuota.consume(enabled: true, limit: 0, now: now, defaults: store)
            }
            try VoiceDailyQuota.consume(enabled: true, limit: 1, now: now, defaults: store)
        }
    }

    @Test func dailyCapPersistsAcrossLimitChangesAndResetsAtLocalMidnight() throws {
        try isolated { store in
            let midnight = Calendar.current.startOfDay(for: .now)
            let yesterday = midnight.addingTimeInterval(-1)
            try VoiceDailyQuota.consume(enabled: true, limit: 1, now: yesterday, defaults: store)
            #expect(throws: APIError.self) {
                try VoiceDailyQuota.consume(enabled: true, limit: 1, now: yesterday, defaults: store)
            }
            try VoiceDailyQuota.consume(enabled: true, limit: 2, now: yesterday, defaults: store)
            #expect(throws: APIError.self) {
                try VoiceDailyQuota.consume(enabled: true, limit: 2, now: yesterday, defaults: store)
            }
            try VoiceDailyQuota.consume(enabled: true, limit: 1, now: midnight, defaults: store)
        }
    }
}
