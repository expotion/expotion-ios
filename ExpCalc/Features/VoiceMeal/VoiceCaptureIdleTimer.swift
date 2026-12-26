import UIKit

@MainActor
protocol VoiceIdleTimer: AnyObject {
    var isIdleTimerDisabled: Bool { get set }
}

extension UIApplication: VoiceIdleTimer {}

/// Keep the live transcript and stop control visible during phone dictation.
/// The timer is app-wide, so two overlapping view tasks must share the original value.
@MainActor
final class VoiceCaptureIdleTimer {
    static let shared = VoiceCaptureIdleTimer(timer: UIApplication.shared)
    private let timer: any VoiceIdleTimer
    private var holders = 0
    private var original = false

    init(timer: any VoiceIdleTimer) {
        self.timer = timer
    }

    func keepAwake(
        since start: Date?,
        sleep: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) async {
        guard let start, !Task.isCancelled else { return }
        let remaining = VoicePolicy.maximumRecordingDuration - max(0, Date().timeIntervalSince(start))
        guard remaining > 0 else { return }
        if holders == 0 {
            original = timer.isIdleTimerDisabled
            timer.isIdleTimerDisabled = true
        }
        holders += 1
        defer {
            holders -= 1
            if holders == 0 { timer.isIdleTimerDisabled = original }
        }
        // SwiftUI cancels this task on stop, scene deactivation and dismissal.
        // The recording limit also bounds the hold if the view stops updating.
        try? await sleep(.seconds(remaining))
    }
}
