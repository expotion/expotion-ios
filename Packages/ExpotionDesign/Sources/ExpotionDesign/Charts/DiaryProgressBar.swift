import SwiftUI

public struct DiaryProgressBar<Fill: ShapeStyle>: View {
    let fraction: Double
    let color: Fill

    public init(fraction: Double, color: Fill) {
        self.fraction = fraction
        self.color = color
    }

    public var body: some View {
        GeometryReader { geometry in
            Capsule().fill(Color.primary.opacity(0.06))
                .overlay(alignment: .leading) {
                    Capsule().fill(color)
                        .frame(width: geometry.size.width * min(1, max(0, fraction)))
                }
        }
        .frame(height: 6.8)
        .accessibilityHidden(true)
    }
}
