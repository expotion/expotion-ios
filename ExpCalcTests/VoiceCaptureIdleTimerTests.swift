import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct VoiceCaptureIdleTimerTests {
    private final class Timer: VoiceIdleTimer {
        var isIdleTimerDisabled = false
    }

    @Test func noHoldOutsideLiveDictationOrAfterLimit() async {
        let timer = Timer()
        let display = VoiceCaptureIdleTimer(timer: timer)
        await display.keepAwake(since: nil) { _ in Issue.record("No recording") }
        let expired = Date.now.addingTimeInterval(-VoicePolicy.maximumRecordingDuration - 1)
        await display.keepAwake(since: expired) { _ in Issue.record("Expired recording") }
        #expect(!timer.isIdleTimerDisabled)
    }

    @Test(arguments: [false, true])
    func restoresPreviousStateOnCancellation(initial: Bool) async {
        let timer = Timer()
        timer.isIdleTimerDisabled = initial
        let display = VoiceCaptureIdleTimer(timer: timer)
        await display.keepAwake(since: .now) { remaining in
            #expect(remaining > .zero && remaining <= .seconds(VoicePolicy.maximumRecordingDuration))
            #expect(timer.isIdleTimerDisabled)
            throw CancellationError()
        }
        #expect(timer.isIdleTimerDisabled == initial)
    }

    @Test func overlappingScenesRestoreOnlyAfterLastRelease() async {
        let timer = Timer()
        let display = VoiceCaptureIdleTimer(timer: timer)
        await display.keepAwake(since: .now) { _ in
            await display.keepAwake(since: .now) { _ in
                #expect(timer.isIdleTimerDisabled)
            }
            #expect(timer.isIdleTimerDisabled)
        }
        #expect(!timer.isIdleTimerDisabled)
    }
}
