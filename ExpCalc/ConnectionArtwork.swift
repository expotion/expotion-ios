import SwiftUI

struct ConnectionArtwork: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ForEach(0..<4, id: \.self) { index in
                wave(index)
            }
            badge
        }
        .frame(width: 117, height: 90)
        .padding(.top, 4)
        .accessibilityHidden(true)
    }

    // The source artwork uses a 1040 × 800 view box and a 720 × 720 pixel grid.
    private func wave(_ index: Int) -> some View {
        let delay = 0.1 + Double(index) * 0.58
        let lift: CGFloat = [0, 10, 13, 0][index]
        let scale: CGFloat = 117 / 1040 * 0.92
        let mask = wavePath(index).applying(
            CGAffineTransform(translationX: 59 * 117 / 1040, y: 20 * 117 / 1040)
                .scaledBy(x: scale, y: scale)
        )
        return Canvas { context, _ in
            context.translateBy(x: 59 * 117 / 1040, y: 20 * 117 / 1040)
            context.scaleBy(x: scale, y: scale)
            for row in 0..<15 {
                for column in 0..<15 {
                    let shift = Int((sin(Double(row) * 0.98 + Double(column) * 0.45) * 1.3).rounded())
                    let shade = min(14, max(0, column + shift + row / 6 - 1))
                    let cell = CGRect(x: CGFloat(column * 48), y: CGFloat(row * 48), width: 48.25, height: 48.25)
                    context.fill(Path(cell), with: .color(Self.palette[shade]))
                }
            }
        }
        .keyframeAnimator(initialValue: CGFloat.zero, repeating: !reduceMotion) { [reduceMotion] pixels, value in
            let pulse = reduceMotion ? 0 : value
            pixels
                .overlay(Self.color(0x003826).opacity(0.14 * (1 - pulse)))
                .overlay(Self.color(0xbcff50).opacity(0.32 * pulse))
                .clipShape(mask)
                .offset(y: -lift * pulse * scale)
        } keyframes: { _ in
            LinearKeyframe(0, duration: delay)
            LinearKeyframe(1, duration: 0.6, timingCurve: .bezier(
                startControlPoint: .init(x: 0.36, y: 0), endControlPoint: .init(x: 0.45, y: 1)))
            LinearKeyframe(0, duration: 0.86, timingCurve: .bezier(
                startControlPoint: .init(x: 0.32, y: 0), endControlPoint: .init(x: 0.48, y: 1)))
            LinearKeyframe(0, duration: 4 - delay - 1.46)
        }
    }

    private func wavePath(_ index: Int) -> Path {
        if index == 0 {
            return Path(ellipseIn: CGRect(x: 302, y: 571, width: 116, height: 116))
        }
        var path = Path()
        path.addArc(center: CGPoint(x: 360, y: 629), radius: CGFloat(174 * index),
                    startAngle: .radians(-.pi / 2 - 0.594), endAngle: .radians(-.pi / 2 + 0.594),
                    clockwise: false)
        return path.strokedPath(.init(lineWidth: 98, lineCap: .round))
    }

    private var badge: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 1040, y: size.height / 800)
            context.translateBy(x: 472, y: 492)
            let pill = Path(roundedRect: CGRect(x: 0, y: 0, width: 550, height: 266),
                            cornerRadius: 133, style: .circular)
            context.fill(pill, with: .color(Self.color(0x111820)))
            context.stroke(pill, with: .color(.white), lineWidth: 18)
            context.translateBy(x: 163.4375, y: 98.575)
            context.scaleBy(x: 0.6375, y: 0.6375)
            var letters = Path()
            letters.move(to: .zero)
            letters.addLine(to: CGPoint(x: 45, y: 108))
            letters.addLine(to: CGPoint(x: 90, y: 0))
            letters.move(to: CGPoint(x: 130, y: 108))
            letters.addLine(to: CGPoint(x: 130, y: 0))
            letters.addLine(to: CGPoint(x: 174, y: 0))
            letters.addCurve(to: CGPoint(x: 174, y: 66), control1: CGPoint(x: 230, y: 0),
                             control2: CGPoint(x: 230, y: 66))
            letters.addLine(to: CGPoint(x: 130, y: 66))
            letters.move(to: CGPoint(x: 267, y: 108))
            letters.addLine(to: CGPoint(x: 267, y: 0))
            letters.addLine(to: CGPoint(x: 350, y: 108))
            letters.addLine(to: CGPoint(x: 350, y: 0))
            context.stroke(letters, with: .color(.white),
                           style: .init(lineWidth: 22, lineCap: .round, lineJoin: .round))
        }
    }

    nonisolated static let palette = [
        0xc8fc66, 0xb5f556, 0xa4e749, 0x94da37, 0x7bcc30,
        0x65bd2e, 0x4caf2a, 0x36a52a, 0x219b2e, 0x0b9234,
        0x008437, 0x00753a, 0x006638, 0x005733, 0x003b24
    ].map { color($0) }

    private nonisolated static func color(_ rgb: Int) -> Color {
        Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
              blue: Double(rgb & 255) / 255)
    }
}
