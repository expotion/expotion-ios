import SwiftUI

public struct ExpCountdownRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    private var diameter: CGFloat { max(32, ceil(ExpTextStyle.caption2.size(at: typeSize) * 1.65 + 8)) }
    let deadline: Date
    let interval: TimeInterval

    public init(deadline: Date, interval: TimeInterval) {
        self.deadline = deadline
        self.interval = interval
    }

    private var updateInterval: TimeInterval { reduceMotion ? 1 : 1.0 / 30 }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: updateInterval)) { context in
            let remaining = max(0, deadline.timeIntervalSince(context.date))
            let fraction = interval > 0 ? min(1, remaining / interval) : 0
            ZStack {
                Circle().strokeBorder(.white.opacity(0.22), lineWidth: 2)
                Circle().trim(from: 0, to: fraction)
                    .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(Int(ceil(remaining)).formatted())
                    .expFont(.caption2, weight: .semibold)
                    .monospacedDigit()
            }
            .frame(width: diameter, height: diameter)
            .accessibilityHidden(true)
        }
    }
}
