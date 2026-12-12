import SwiftUI

struct CalorieProgressRing<ProgressStyle: ShapeStyle>: View {
    let progress: NutritionProgress
    let width: CGFloat
    let track: Color
    let baseStyle: ProgressStyle

    var body: some View {
        ZStack {
            let gaining = progress.mode == .gain && progress.overflow > 0
            Circle().strokeBorder(track, lineWidth: width)
            arc(progress.base, width: width, style: baseStyle)
                .overlay {
                    if gaining { Circle().strokeBorder(.white.opacity(0.28), lineWidth: width) }
                }
            if progress.mode == .gain {
                arc(progress.overflow, width: width * 1.5, style: baseStyle)
            } else {
                arc(progress.overflow, width: width, style: Color.red)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func arc(_ fraction: Double, width: CGFloat, style: some ShapeStyle) -> some View {
        if fraction >= 1 {
            Circle().stroke(style, lineWidth: width).padding(self.width / 2)
        } else if fraction > 0 {
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(style, style: StrokeStyle(lineWidth: width, lineCap: width > self.width ? .butt : .round))
                .rotationEffect(.degrees(-90))
                .padding(self.width / 2)
        }
    }
}

struct NutritionProgressBar<Fill: ShapeStyle>: View {
    let progress: NutritionProgress
    let color: Fill
    let track: Color
    let height: CGFloat

    var body: some View {
        GeometryReader { geometry in
            Capsule().fill(track)
                .overlay(alignment: .leading) {
                    Capsule().fill(color)
                        .frame(width: geometry.size.width * progress.base)
                }
                .overlay(alignment: .leading) {
                    if progress.overflow > 0 {
                        let width = geometry.size.width * progress.overflow
                        if progress.mode == .gain {
                            Capsule().fill(color).frame(width: width, height: height * 1.5)
                        } else {
                            Capsule().fill(.red).frame(width: width)
                        }
                    }
                }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
