import ExpotionDesign
import SwiftUI
import UIKit

struct MyDishSticker: View {
    var body: some View {
        OwnershipSticker(asset: "MyDishFrames")
            .frame(width: 50, height: 20)
            .accessibilityLabel(L("Моё блюдо"))
    }
}

struct MyProductMark: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let capHeight = UIFont.systemFont(ofSize: ExpTextStyle.headline.size(at: typeSize), weight: .semibold).capHeight
        OwnershipSticker(asset: "MyProductFrames")
            .frame(width: 14, height: 14)
            .alignmentGuide(.firstTextBaseline) { ($0.height + capHeight) / 2 }
            .accessibilityLabel(L("Создано мной"))
    }
}

// moe-motion.svg and dot.svg sampled at 25 fps into 10 × 10 transparent atlases.
// Core Animation changes only the crop, without a display timer or view updates per row.
private struct OwnershipSticker: UIViewRepresentable {
    let asset: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    private static let frames: [NSValue] = (0..<100).map { index in
        let x = CGFloat(index % 10) / 10
        let y = CGFloat(index / 10) / 10
        return NSValue(cgRect: CGRect(x: x, y: y, width: 0.1, height: 0.1))
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.isOpaque = false
        view.backgroundColor = .clear
        view.layer.contents = UIImage(named: asset)?.cgImage
        view.layer.contentsRect = Self.frames[0].cgRectValue
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        let layer = uiView.layer
        let key = "ownershipGlow"
        guard !reduceMotion, phase == .active else {
            layer.removeAnimation(forKey: key)
            return
        }
        guard layer.animation(forKey: key) == nil else { return }
        let glow = CAKeyframeAnimation(keyPath: "contentsRect")
        glow.values = Self.frames
        glow.calculationMode = .discrete
        glow.duration = 4
        glow.repeatCount = .infinity
        layer.add(glow, forKey: key)
    }
}
