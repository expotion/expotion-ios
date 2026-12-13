import ImageIO
import SwiftUI
import UIKit

struct IllustrationSprite: View {
    enum Art: String {
        case welcome = "GoalWelcome"
        case emptyHistory = "EmptyHistory"

        var columns: Int { self == .welcome ? 10 : 15 }
    }

    let art: Art
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SpriteView(art: art, reduceMotion: reduceMotion)
            .aspectRatio(1, contentMode: .fit)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// Both sheets have ten rows, sampled at 30 fps.
// The first tile is the resting pose, also shown once the animation is removed.
private struct SpriteView: UIViewRepresentable {
    let art: IllustrationSprite.Art
    let reduceMotion: Bool

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isOpaque = false
        guard let url = Bundle.main.url(forResource: art.rawValue, withExtension: "webp"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return view }

        let columns = art.columns
        let width = 1 / CGFloat(columns)
        view.layer.contents = sheet
        view.layer.contentsRect = CGRect(x: 0, y: 0, width: width, height: 0.1)
        if !reduceMotion {
            let animation = CAKeyframeAnimation(keyPath: "contentsRect")
            animation.calculationMode = .discrete
            animation.values = (0..<(columns * 10)).map { index in
                let x = CGFloat(index % columns) * width
                let y = CGFloat(index / columns) / 10
                return NSValue(cgRect: CGRect(x: x, y: y, width: width, height: 0.1))
            }
            animation.duration = Double(columns * 10) / 30
            if art == .welcome {
                // Hold the resting pose until the SVG’s four-second cycle restarts.
                animation.values = (animation.values ?? []) + Array(repeating: NSValue(cgRect: view.layer.contentsRect), count: 20)
                animation.duration = 4
                animation.repeatCount = .infinity
            }
            view.layer.add(animation, forKey: "illustration")
        }
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        if reduceMotion { view.layer.removeAnimation(forKey: "illustration") }
    }
}
