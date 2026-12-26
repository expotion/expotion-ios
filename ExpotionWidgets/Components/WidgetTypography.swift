import SwiftUI

// WidgetKit fixes the canvas size. Grow text with Dynamic Type until it reaches
// the space budget for its row, then prefer fewer labels over smaller digits.
private struct WidgetFont: ViewModifier {
    @ScaledMetric(relativeTo: .body) private var bodyPoints: CGFloat = 17
    let points: CGFloat
    let maximum: CGFloat
    let weight: Font.Weight

    func body(content: Content) -> some View {
        let size = min(maximum, points * max(1, bodyPoints / 17))
        content.font(.system(size: size, weight: weight))
    }
}

extension View {
    func widgetFont(_ points: CGFloat, upTo maximum: CGFloat, weight: Font.Weight = .regular) -> some View {
        modifier(WidgetFont(points: points, maximum: maximum, weight: weight))
    }
}

/// Keep the full label for VoiceOver even if only its compact form fits.
struct WidgetLabel: View {
    let title: String
    let compact: String

    init(_ title: String, compact: String) {
        self.title = title
        self.compact = compact
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(title).fixedSize()
            Text(compact)
        }
        .accessibilityLabel(title)
    }
}
