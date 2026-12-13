import Foundation
import Testing
@testable import ExpCalc

struct VoicePreviewGateTests {
    @Test func onlyCompleteDistinctPhrasesWithinBudget() {
        var gate = VoicePreviewGate()
        let start = ContinuousClock.now
        func pause(_ seconds: Int) -> ContinuousClock.Instant {
            let time = start + .seconds(seconds)
            gate.textChanged(now: time)
            for i in 0...10 { gate.level(0.1, now: time + .milliseconds(i * 100)) }
            return time + .seconds(1)
        }
        let first = pause(0)
        for draft in ["рис", "рис 100", "рис 100 г и", "рис 100 г и молоко"] {
            #expect(gate.take(draft, now: first) == nil)
        }
        #expect(gate.take("рис 100 г", now: first) != nil)
        let early = pause(2)
        #expect(gate.take("рис 200 г", now: early) == nil)
        let next = pause(5)
        #expect(gate.take(" РИС 100 г!", now: next) == nil)
        #expect(gate.take("рис 200 г", now: next) != nil)
        let third = pause(10)
        #expect(gate.take("рис 300 г", now: third) == nil)
        let later = pause(16)
        #expect(gate.take("рис 300 г", now: later) != nil)
    }

    @Test func noPreviewDuringSpeechMissingSamplesOrAfterStop() {
        var gate = VoicePreviewGate()
        let start = ContinuousClock.now
        for i in 0...20 { gate.level(0.7, now: start + .milliseconds(i * 100)) }
        #expect(gate.take("рис 100 г", now: start + .seconds(2)) == nil)
        gate.level(0.1, now: start + .seconds(3))
        gate.level(0.1, now: start + .seconds(5))
        #expect(gate.take("рис 100 г", now: start + .seconds(5)) == nil)
        for i in 51...60 { gate.level(0.1, now: start + .milliseconds(i * 100)) }
        gate.level(nil, now: start + .seconds(6))
        #expect(gate.take("рис 100 г", now: start + .seconds(6)) == nil)
    }
}
