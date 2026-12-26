#if DEBUG
import Foundation
import Testing
@testable import ExpCalc

struct WatchVoiceMeterTests {
    @Test func silenceAndNoiseBelowTheFloorStayAtRest() {
        for power: Float in [0, 1e-8, -1, .nan, .infinity] {
            let level = WatchVoiceMeter.level(forPower: power)
            #expect(level == 0)
            #expect(WatchVoiceMeter.barHeight(level: level, available: 36) == 3)
        }
    }

    @Test func quietSpeechMovesEvenShortBars() {
        let quiet = WatchVoiceMeter.level(forPower: 1e-6) // -60 dBFS
        #expect(WatchVoiceMeter.barHeight(level: quiet, available: 36) > 10)
        #expect(WatchVoiceMeter.barHeight(level: quiet, available: 8) > 4)
        let whisper = WatchVoiceMeter.level(forPower: 1e-7) // -70 dBFS
        #expect(WatchVoiceMeter.barHeight(level: whisper, available: 36) > 3)
        #expect(whisper < quiet)
    }

    @Test func louderSpeechKeepsDetailAndPeaksStayInBounds() {
        var previous: Float = 0
        for db in -71...0 {
            let level = WatchVoiceMeter.level(forPower: pow(10, Float(db) / 10))
            #expect(level > previous)
            #expect(level <= 1)
            previous = level
        }
        #expect(WatchVoiceMeter.level(forPower: 1e-3) < 0.8)
        #expect(WatchVoiceMeter.level(forPower: 1) == 1)
        #expect(WatchVoiceMeter.level(forPower: 2) == 1)
        #expect(WatchVoiceMeter.barHeight(level: 1, available: 36) == 36)
    }
}
#endif
