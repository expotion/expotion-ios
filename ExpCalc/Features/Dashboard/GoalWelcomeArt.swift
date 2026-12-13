import ImageIO
import SwiftUI
import UIKit

struct GoalWelcomeArt: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GoalWelcomeSprite(reduceMotion: reduceMotion)
            .aspectRatio(1, contentMode: .fit)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// Marketing’s expotion-xp-match, sampled at 30 fps without the trailing idle hold.
// The first tile is the resting pose, also shown once the animation is removed.
private struct GoalWelcomeSprite: UIViewRepresentable {
    let reduceMotion: Bool

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isOpaque = false
        guard let url = Bundle.main.url(forResource: "GoalWelcome", withExtension: "webp"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return view }

        view.layer.contents = sheet
        view.layer.contentsRect = CGRect(x: 0, y: 0, width: 0.1, height: 0.1)
        if !reduceMotion {
            let animation = CAKeyframeAnimation(keyPath: "contentsRect")
            animation.calculationMode = .discrete
            animation.values = (0..<100).map { index in
                let x = CGFloat(index % 10) / 10
                let y = CGFloat(index / 10) / 10
                return NSValue(cgRect: CGRect(x: x, y: y, width: 0.1, height: 0.1))
            }
            animation.duration = 100.0 / 30
            view.layer.add(animation, forKey: "goalWelcome")
        }
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        if reduceMotion { view.layer.removeAnimation(forKey: "goalWelcome") }
    }
}
