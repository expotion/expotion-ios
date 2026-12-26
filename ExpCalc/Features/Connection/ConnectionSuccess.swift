import Accessibility
import ExpotionDesign
import SwiftUI

struct ConnectionSuccess: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var animate = false

    private struct Frame {
        var scale: CGFloat = 0
        var distance: CGFloat = 176
        var length: CGFloat = 0
        var opacity: Double = 0
        var light: CGFloat = -2
    }

    var body: some View {
        let side: CGFloat = typeSize.isAccessibilitySize ? 80 : 132
        VStack(spacing: 8) {
            Color.clear.frame(width: side, height: side)
                .keyframeAnimator(initialValue: Frame(), trigger: animate) { [reduceMotion] view, frame in
                    view.overlay {
                        Self.artwork(reduceMotion ? Frame(scale: 1) : frame)
                    }
                } keyframes: { _ in
                    KeyframeTrack(\.scale) {
                        LinearKeyframe(1.16, duration: 0.32, timingCurve: .bezier(
                            startControlPoint: .init(x: 0.22, y: 0.58), endControlPoint: .init(x: 0.34, y: 1)))
                        LinearKeyframe(0.965, duration: 0.19, timingCurve: .bezier(
                            startControlPoint: .init(x: 0.38, y: 0), endControlPoint: .init(x: 0.52, y: 1)))
                        LinearKeyframe(1, duration: 0.19, timingCurve: .bezier(
                            startControlPoint: .init(x: 0.28, y: 0), endControlPoint: .init(x: 0.48, y: 1)))
                    }
                    KeyframeTrack(\.distance) {
                        LinearKeyframe(176, duration: 0.24)
                        LinearKeyframe(241, duration: 0.2592, timingCurve: .bezier(
                            startControlPoint: .init(x: 0.18, y: 0.6), endControlPoint: .init(x: 0.32, y: 1)))
                        LinearKeyframe(267, duration: 0.2808, timingCurve: .bezier(
                            startControlPoint: .init(x: 0.28, y: 0.55), endControlPoint: .init(x: 0.5, y: 1)))
                    }
                    KeyframeTrack(\.length) {
                        LinearKeyframe(0, duration: 0.24)
                        LinearKeyframe(44, duration: 0.2052)
                        LinearKeyframe(0, duration: 0.3348)
                    }
                    KeyframeTrack(\.opacity) {
                        LinearKeyframe(0, duration: 0.24)
                        LinearKeyframe(1, duration: 0.081)
                        LinearKeyframe(1, duration: 0.216)
                        LinearKeyframe(0, duration: 0.243)
                    }
                    KeyframeTrack(\.light) {
                        LinearKeyframe(-2, duration: 0.19)
                        LinearKeyframe(13, duration: 0.59)
                    }
                }
                .accessibilityHidden(true)
            Text(L("Подключение восстановлено"))
                .expFont(.title3, weight: .medium).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear {
            animate = !reduceMotion
            // This confirmation goes away before VoiceOver can move focus to it.
            AccessibilityNotification.Announcement(L("Подключение восстановлено")).post()
        }
    }

    private nonisolated static func artwork(_ frame: Frame) -> some View {
        Canvas { context, size in
            let colors = ConnectionArtwork.palette
            context.scaleBy(x: size.width / 600, y: size.height / 600)
            context.translateBy(x: 300, y: 300)
            if frame.opacity > 0 {
                for (i, angle) in [-159, -127, -94, -62, -8, 28, 64, 100, 140].enumerated() {
                    var ray = context
                    ray.opacity = frame.opacity
                    ray.rotate(by: .degrees(Double(angle)))
                    var line = Path()
                    line.move(to: CGPoint(x: frame.distance, y: 0))
                    line.addLine(to: CGPoint(x: frame.distance + frame.length, y: 0))
                    ray.stroke(line, with: .color(colors[4 + i % 7]), style: .init(lineWidth: 15, lineCap: .round))
                }
            }
            guard frame.scale > 0 else { return }
            context.scaleBy(x: frame.scale, y: frame.scale)
            context.translateBy(x: -300, y: -300)
            var tick = Path()
            tick.move(to: CGPoint(x: 126, y: 294))
            tick.addLine(to: CGPoint(x: 246, y: 414))
            tick.addLine(to: CGPoint(x: 474, y: 186))
            context.clip(to: tick.strokedPath(.init(lineWidth: 108, lineCap: .round, lineJoin: .round)))
            for y in 0..<9 {
                for x in 0..<11 {
                    let shade = x + Int(Double(y) * 0.65) - 1 + Int(sin(Double(x) * 1.5 + Double(y)).rounded())
                    let tile = Path(CGRect(x: CGFloat(36 + x * 48), y: CGFloat(84 + y * 48), width: 48.2, height: 48.2))
                    context.fill(tile, with: .color(colors[min(14, max(0, shade))]))
                    let pulse = max(0, 1 - abs(CGFloat(x) - frame.light) / 2)
                    context.fill(tile, with: .color(colors[0].opacity(0.32 * Double(pulse))))
                }
            }
        }
    }
}
