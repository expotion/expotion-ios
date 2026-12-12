import SwiftUI

// Timings and layer coordinates match Marketing’s mail-bounce-v1 (720 × 600).
// The first run starts closed. Sending runs the closing segment, then opens again.
struct LoginEnvelope: View {
    let delivery: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now
    @State private var finished = false

    private var duration: Double { delivery == 0 ? 1.6 : 2.5 }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: finished || reduceMotion)) { tick in
            let elapsed = max(0, tick.date.timeIntervalSince(start))
            let time = finished || reduceMotion ? 1.6 : Self.phase(elapsed, sending: delivery > 0)
            Canvas { context, size in
                Self.draw(time, in: &context, size: size)
            }
        }
        .task {
            guard !reduceMotion else { finished = true; return }
            do {
                try await Task.sleep(for: .seconds(duration))
                finished = true
            } catch { return }
        }
    }

    private static func phase(_ elapsed: Double, sending: Bool) -> Double {
        guard sending else { return min(elapsed, 1.6) }
        // Skip the idle holds at both ends of the original loop.
        return elapsed < 1.2 ? 2.79 + elapsed : min(1.6, elapsed - 1.2 + 0.30)
    }

    private static func curve(_ time: Double, _ points: [(Double, Double)]) -> Double {
        for (a, b) in zip(points, points.dropFirst()) where time <= b.0 {
            let progress = max(0, (time - a.0) / (b.0 - a.0))
            return a.1 + (b.1 - a.1) * (1 - cos(.pi * progress)) / 2
        }
        return points.last?.1 ?? 0
    }

    private static func draw(_ t: Double, in context: inout GraphicsContext, size: CGSize) {
        let scale = min(size.width / 720, size.height / 600)
        let bounds = CGRect(x: 0, y: 0, width: 720, height: 600)
        let jump = curve(t, [(0.46,0), (0.67,-32), (0.884,0), (1,-5), (1.13,0)])
        let stretch = curve(t, [(0.27,1), (0.45,0.924), (0.585,1.044), (0.72,1),
                                (0.884,0.951), (1.018,1.015), (1.16,1), (3.23,1),
                                (3.38,0.966), (3.49,1.017), (3.59,1), (3.708,0.96),
                                (3.82,1.011), (3.96,1)])
        context.translateBy(x: size.width / 2, y: size.height / 2 + scale * (230 + jump))
        context.scaleBy(x: scale / sqrt(stretch), y: scale * stretch)
        context.translateBy(x: -360, y: -530)

        let flap = curve(t, [(0.5,-1), (0.93,1), (1.04,0.957), (1.17,1),
                             (3.32,1), (3.7,-1), (3.78,-0.963), (3.88,-1)])
        var hinge = context
        hinge.translateBy(x: 0, y: 266)
        hinge.scaleBy(x: 1, y: flap)
        hinge.translateBy(x: 0, y: -266)
        if flap > 0 { hinge.draw(Image("MailInside"), in: bounds) }
        context.draw(Image("MailBack"), in: bounds)
        let lift = curve(t, [(0.72,442), (1.13,94), (1.305,126), (1.45,117),
                             (1.6,120), (2.82,120), (2.98,110), (3.38,442)])
        var letter = context
        letter.clip(to: Path(CGRect(x: 130, y: 0, width: 460, height: 490)))
        letter.draw(Image("MailPaper"), in: bounds.offsetBy(dx: 0, dy: lift - 120))
        context.draw(Image("MailFront"), in: bounds)
        if flap < 0 { hinge.draw(Image("MailLid"), in: bounds) }

        let rays: [(Double, Double, Double, Double)] = [(98,272,-32,-14), (557,121,32,-45), (588,169,53,-21)]
        for (index, ray) in rays.enumerated() {
            let k = curve(t - Double(index) * 0.055, [(1,0), (1.17,1.19), (1.28,0.93),
                                                       (1.4,1), (2.79,1), (2.985,0)])
            guard k > 0 else { continue }
            var line = Path()
            line.move(to: CGPoint(x: ray.0, y: ray.1))
            line.addLine(to: CGPoint(x: ray.0 + k * ray.2, y: ray.1 + k * ray.3))
            context.stroke(line, with: .color(Color(red: 0, green: 0.718, blue: 0.278)),
                           style: StrokeStyle(lineWidth: 20 * k, lineCap: .round))
        }
    }
}
