import ImageIO
import SwiftUI
import UIKit

struct MembershipHeart: UIViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeUIView(context: Context) -> HeartView {
        let view = HeartView()
        view.isOpaque = false
        view.isUserInteractionEnabled = false
        view.layer.contents = HeartView.sheet
        view.layer.contentsRect = HeartView.tile(0)
        return view
    }

    func updateUIView(_ view: HeartView, context: Context) {
        view.reduceMotion = reduceMotion
    }

    final class HeartView: UIView {
        // heart-green.svg, sampled at 30 fps. Tile 0 is the resting frame,
        // 1...33 contain the entrance and XP, 34...53 the two quiet beats.
        static let sheet: CGImage? = {
            guard let url = Bundle.main.url(forResource: "MembershipHeart", withExtension: "webp"),
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }()

        static func tile(_ index: Int) -> CGRect {
            CGRect(x: CGFloat(index % 9) / 9, y: CGFloat(index / 9) / 6, width: 1.0 / 9, height: 1.0 / 6)
        }

        var reduceMotion = false {
            didSet {
                if oldValue != reduceMotion { play() }
            }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            play()
        }

        private func play() {
            layer.removeAnimation(forKey: "entrance")
            layer.removeAnimation(forKey: "heartbeat")
            guard window != nil, !reduceMotion else { return }

            func sequence(_ frames: ClosedRange<Int>, duration: Double) -> CAKeyframeAnimation {
                let animation = CAKeyframeAnimation(keyPath: "contentsRect")
                animation.calculationMode = .discrete
                animation.duration = duration
                animation.values = frames.map { NSValue(cgRect: Self.tile($0)) }
                animation.keyTimes = frames.map { NSNumber(value: Double($0 - frames.lowerBound) / (30 * duration)) }
                return animation
            }

            layer.add(sequence(1...33, duration: 1.1), forKey: "entrance")
            let heartbeat = sequence(34...53, duration: 3.8)
            heartbeat.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + 2.85
            heartbeat.repeatCount = .infinity
            layer.add(heartbeat, forKey: "heartbeat")
        }
    }
}

struct MembershipDays: View {
    let days: Int
    let progress: Double
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var active: Color {
        switch days {
        case 23...: Color(red: 18/255, green: 170/255, blue: 80/255)
        case 16...: Color(red: 153/255, green: 213/255, blue: 34/255)
        case 8...: Color(red: 1, green: 195/255, blue: 24/255)
        default: Color(red: 243/255, green: 67/255, blue: 67/255)
        }
    }

    var body: some View {
        let filled = min(30, max(0, (progress * 30).rounded()))
        let empty = scheme == .dark ? Color(uiColor: .systemGray4) : Color(red: 229/255, green: 233/255, blue: 231/255)
        GeometryReader { proxy in
            HStack(spacing: proxy.size.width * 0.004) {
                ForEach(0..<30, id: \.self) { index in
                    Rectangle().fill(Double(index) < filled ? active : empty)
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 6)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: days)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Осталось дней"))
        .accessibilityValue(String(days))
    }
}
