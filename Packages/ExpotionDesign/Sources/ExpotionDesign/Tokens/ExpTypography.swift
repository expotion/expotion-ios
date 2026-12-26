import SwiftUI

public enum ExpTextStyle: Sendable {
    case caption2, caption, footnote, subheadline, body, headline, title3, title2, largeTitle, calorieTotal

    private var baseSize: CGFloat {
        switch self {
        case .caption2: 12
        case .caption: 13
        case .footnote: 14
        case .subheadline: 15
        case .body: 17
        case .headline: 16
        case .title3: 19
        case .title2: 21
        case .largeTitle: 30
        case .calorieTotal: 48
        }
    }

    public func size(at typeSize: DynamicTypeSize) -> CGFloat {
        let points = baseSize
        // Grow through all five accessibility categories without letting short interface
        // labels consume the whole screen. Long-form native text retains its system style.
        let maximum: CGFloat
        switch self {
        case .caption2: maximum = 20
        case .caption: maximum = 21
        case .footnote: maximum = 23
        case .subheadline: maximum = 24
        case .headline, .body: maximum = 26
        case .title3: maximum = 29
        case .title2: maximum = 32
        case .largeTitle: maximum = 40
        case .calorieTotal: maximum = 68
        }
        let fraction: CGFloat
        switch typeSize {
        case .xSmall: return points
        case .small: return points * 1.025
        case .medium: return points * 1.05
        case .large: return points * 1.075
        case .xLarge: return points * 1.125
        case .xxLarge: return points * 1.175
        case .xxxLarge: return points * 1.225
        case .accessibility1: fraction = 0.2
        case .accessibility2: fraction = 0.4
        case .accessibility3: fraction = 0.6
        case .accessibility4: fraction = 0.8
        default: fraction = 1
        }
        let start = points * 1.225
        return start + fraction * (maximum - start)
    }
}

private struct ExpFontModifier: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    let style: ExpTextStyle
    let weight: Font.Weight
    let design: Font.Design

    func body(content: Content) -> some View {
        content.font(.system(size: style.size(at: typeSize), weight: weight, design: design))
    }
}

public extension View {
    func expFont(_ style: ExpTextStyle, weight: Font.Weight? = nil, design: Font.Design = .default) -> some View {
        modifier(ExpFontModifier(style: style, weight: weight ?? (style == .headline ? .semibold : .regular), design: design))
    }
}
