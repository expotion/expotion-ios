import SwiftUI

struct CalorieProgressRing<ProgressStyle: ShapeStyle>: View {
    let progress: CalorieProgress
    let width: CGFloat
    let track: Color
    let baseStyle: ProgressStyle

    var body: some View {
        ZStack {
            Circle().strokeBorder(track, lineWidth: width)
            if progress.overflow < 1 {
                arc(progress.base, style: baseStyle)
            }
            arc(progress.overflow, style: Color.red)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func arc(_ fraction: Double, style: some ShapeStyle) -> some View {
        if fraction >= 1 {
            Circle().strokeBorder(style, lineWidth: width)
        } else if fraction > 0 {
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(style, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(width / 2)
        }
    }
}
