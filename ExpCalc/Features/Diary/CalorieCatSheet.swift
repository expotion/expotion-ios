import ExpotionDesign
import SwiftUI

struct CalorieCatSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var height: CGFloat = 278

    var body: some View {
        VStack(spacing: 14) {
            CatArtwork(still: reduceMotion)
                .id(reduceMotion)
                .frame(width: 174, height: 174)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            Text("найс хаваешь")
                .font(.system(.title2, weight: .bold))
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("diary.cat.caption")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 24)
        .padding(.top, 34)
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .overlay(alignment: .topTrailing) {
            ExpIconButton(title: "Закрыть", icon: "xmark", size: 36) { dismiss() }
                .accessibilityIdentifier("diary.cat.close")
                .padding(18)
        }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.white)
        .preferredColorScheme(.light)
        .presentationCornerRadius(34)
    }
}

// Keep the original SVG's independent head, tongue and paw animations.
private struct CatArtwork: View {
    let still: Bool
    @State private var start = Date.now

    // Normalized key times and transforms from cat.svg, on its 600 × 600 canvas.
    private static let frames: [(time: Double, head: Double, tongue: Double, paw: Double)] = [
        (0, -4, 1, -13), (0.13, 0, 0.74, 14), (0.28, -6, 1.09, -14),
        (0.43, 1, 0.83, 15), (0.58, -5, 1.06, -14), (0.73, 1, 0.77, 14),
        (0.88, -5, 1.02, -14), (1, -4, 1, -13)
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { timeline in
            let time = still ? 0 : (max(0, timeline.date.timeIntervalSince(start)) / 2.4)
                .truncatingRemainder(dividingBy: 1)
            let index = Self.frames.firstIndex { $0.time > time } ?? Self.frames.count - 1
            let a = Self.frames[index - 1], b = Self.frames[index]
            let t = (1 - cos(.pi * (time - a.time) / (b.time - a.time))) / 2
            ZStack {
                ZStack {
                    Image("CalorieCatHead").resizable()
                    Image("CalorieCatTongue").resizable()
                        .scaleEffect(x: 1, y: a.tongue + (b.tongue - a.tongue) * t,
                                     anchor: UnitPoint(x: 308 / 600, y: 362 / 600))
                    Image("CalorieCatMuzzle").resizable()
                }
                .rotationEffect(.degrees(a.head + (b.head - a.head) * t),
                                anchor: UnitPoint(x: 320 / 600, y: 320 / 600))
                Image("CalorieCatPaw").resizable()
                    .rotationEffect(.degrees(a.paw + (b.paw - a.paw) * t),
                                    anchor: UnitPoint(x: 182 / 600, y: 520 / 600))
            }
        }
    }
}
