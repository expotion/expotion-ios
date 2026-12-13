import Foundation

enum VoicePolicy {
    static let transcriptCheckInterval: Duration = .milliseconds(200)
    static let speechPause: Duration = .milliseconds(900)
    static let minimumPreviewInterval: Duration = .seconds(4)
    static let liveSearchDebounce: Duration = .milliseconds(450)
    static let reviewSearchDebounce: Duration = .milliseconds(220)

    static let minimumRecordingDuration: TimeInterval = 0.5
    static let maximumRecordingDuration: TimeInterval = 119
    static let waveformBars = 28
    static let maximumAmount: Double = 100_000
}
