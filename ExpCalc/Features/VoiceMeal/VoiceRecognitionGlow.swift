import ExpotionDesign
import SwiftUI

extension View {
    func voiceRecognitionGlow(active: Bool, cornerRadius: CGFloat = 13) -> some View {
        overlay {
            if active {
                VoiceRecognitionGlow(radius: cornerRadius)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct VoiceRecognitionGlow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    let radius: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(ExpCalcStyle.green.opacity(reduceMotion ? 0.6 : 0.22), lineWidth: 1.5)
            if !reduceMotion && scenePhase == .active {
                RecognitionLight(radius: radius)
            }
        }
    }
}

private struct RecognitionLight: View {
    let radius: CGFloat
    @State private var progress: CGFloat = 0

    var body: some View {
        ZStack {
            trail(0.26, width: 9).foregroundStyle(ExpCalcStyle.green.opacity(0.48)).blur(radius: 7)
            trail(0.16, width: 3).foregroundStyle(Color.green.opacity(0.78)).blur(radius: 2)
            trail(0.09, width: 1.8).foregroundStyle(Color.green)
            trail(0.035, width: 1.25).foregroundStyle(Color.mint)
        }
        .onAppear {
            withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: false)) {
                progress = 1
            }
        }
    }

    private func trail(_ length: CGFloat, width: CGFloat) -> some View {
        RecognitionTrail(progress: progress, radius: radius, length: length)
            .stroke(style: StrokeStyle(lineWidth: width, lineCap: .round))
    }
}

/// Trim along the actual contour so a long, narrow card has uniform sweep speed.
private struct RecognitionTrail: Shape {
    var progress: CGFloat
    let radius: CGFloat
    let length: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let contour = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect)
        let start = progress - length
        var path = contour.trimmedPath(from: max(0, start), to: progress)
        if start < 0 {
            path.addPath(contour.trimmedPath(from: 1 + start, to: 1))
        }
        return path
    }
}
