import ExpotionDesign
import SwiftUI

// Only the canvases sample the envelope. Microphone ticks never invalidate the editor.
@MainActor
final class VoiceLightMeter {
    private var start = 0.0
    private var target = 0.0
    private var changed = 0.0

    func push(_ sample: Float, at time: Double = CACurrentMediaTime()) {
        start = level(at: time)
        // LiveVoiceAudio maps -54…0 dB to 0…1 with a floor for the waveform.
        target = min(1, max(0, (Double(sample) - 0.15) / 0.62))
        changed = time
    }

    func level(at time: Double) -> Double {
        let age = max(0, time - changed)
        let rate = target > start ? 14.0 : 3.5
        let value = target + (start - target) * exp(-rate * min(age, 0.14))
        return value * exp(-3.5 * max(0, age - 0.14))
    }
}

extension EnvironmentValues {
    @Entry var voiceLightMeter: VoiceLightMeter? = nil
}

extension View {
    func voiceRecognitionGlow(active: Bool, cornerRadius: CGFloat = 13) -> some View {
        overlay {
            if active { VoiceRecognitionGlow(radius: cornerRadius, processing: true) }
        }
    }
}

struct VoiceRecognitionGlow: View {
    @Environment(\.voiceLightMeter) private var meter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @State private var epoch = CACurrentMediaTime()
    let radius: CGFloat
    var processing = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / (processing ? 30 : 60),
                                paused: reduceMotion || phase != .active)) { _ in
            let now = CACurrentMediaTime()
            let t = reduceMotion ? 0 : (now - epoch) * (processing ? 1.85 : 1)
            let power = reduceMotion ? 0 : meter?.level(at: now) ?? 0
            let level = processing ? max(power, 0.47) : power
            let dark = scheme == .dark
            Canvas { context, size in
                let field = CGRect(origin: .zero, size: size).insetBy(dx: 14, dy: 14)
                guard field.width > 0, field.height > 0 else { return }
                let outline = Path(roundedRect: field, cornerRadius: radius, style: .continuous)
                let green = Color(red: 0.03, green: 0.85, blue: 0.39)
                let mint = Color(red: 0.18, green: 0.98, blue: 0.75)
                let energy = 0.18 + level * 0.28
                var inside = context
                inside.clip(to: outline)
                var rim = context
                rim.clip(to: outline.strokedPath(.init(lineWidth: 1.25)))
                context.stroke(outline, with: .color(green.opacity(0.35 + energy)), lineWidth: 1.15)
                for i in 0..<6 {
                    let phase = Double(i) * 2.4
                    let wave = t * (0.82 + 0.05 * Double(i)) + phase
                    let x = field.midX + field.width * 0.49 * sin(wave)
                    let side = i.isMultiple(of: 2) ? -1.0 : 1.0
                    let y = field.midY + side * field.height * 0.5
                    let pulse = 0.5 + 0.5 * cos(2.4 * wave + phase)
                    let depth = 11 + 9 * pulse + level * (11 + 17 * pulse)
                    let tint = i.isMultiple(of: 3) ? mint : green
                    func pool(_ layer: inout GraphicsContext, _ color: Color, _ alpha: Double,
                              _ width: Double, _ height: Double, _ offset: Double) {
                        var light = layer
                        light.translateBy(x: x, y: y - side * offset)
                        light.scaleBy(x: width, y: height)
                        let gradient = Gradient(colors: [color.opacity(alpha), color.opacity(alpha * 0.5), color.opacity(0)])
                        light.fill(Path(CGRect(x: -1, y: -1, width: 2, height: 2)),
                                   with: .radialGradient(gradient, center: .zero, startRadius: 0, endRadius: 1))
                    }
                    pool(&context, tint, energy * 0.4, 58, 12, 0)
                    pool(&inside, tint, energy * (dark ? 0.6 : 1), 70 + 42 * pulse, depth, 0)
                    pool(&rim, .white, 0.25 + 0.72 * pulse, 42, 18, 0)
                    let flash = max(0, level - 0.32) * pulse
                    if flash > 0.01 {
                        pool(&inside, .white, flash * (dark ? 0.39 : 1.36), 25 + pulse * 38,
                             depth * 0.81, depth * 0.23)
                    }
                }
            }
            .padding(-14)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
