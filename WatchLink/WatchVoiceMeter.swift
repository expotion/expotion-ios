#if os(watchOS) || DEBUG
import Foundation

enum WatchVoiceMeter {
    /// Display only. The samples sent to the phone retain their original gain.
    static func level(forPower power: Float) -> Float {
        guard power.isFinite, power > 0 else { return 0 }
        let decibels = 10 * log10(power)
        // Give quiet syllables (-72…-36 dBFS) 70% of the scale, leaving
        // headroom for louder speech all the way up to full scale.
        if decibels < -36 {
            return 0.7 * max(0, (decibels + 72) / 36)
        }
        return 0.7 + 0.3 * min(1, (decibels + 36) / 36)
    }

    static func barHeight(level: Float, available: CGFloat) -> CGFloat {
        let baseline = min(3, available)
        return baseline + (available - baseline) * CGFloat(level)
    }
}
#endif
