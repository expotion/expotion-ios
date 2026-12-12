import SwiftUI

public enum ExpTextStyle: Sendable {
    case caption2, caption, footnote, subheadline, body, headline, title3, title2, largeTitle, calorieTotal

    private var metrics: (points: CGFloat, style: UIFont.TextStyle) {
        switch self {
        case .caption2: (12, .caption2)
        case .caption: (13, .caption1)
        case .footnote: (14, .footnote)
        case .subheadline: (15, .subheadline)
        case .body: (17, .body)
        case .headline: (16, .headline)
        case .title3: (19, .title3)
        case .title2: (21, .title2)
        case .largeTitle: (30, .largeTitle)
        case .calorieTotal: (48, .largeTitle)
        }
    }

    public func size(at typeSize: DynamicTypeSize) -> CGFloat {
        let (points, style) = metrics
        switch typeSize {
        case .xSmall: return points
        case .small: return points * 1.025
        case .medium: return points * 1.05
        case .large: return points * 1.075
        case .xLarge: return points * 1.125
        case .xxLarge: return points * 1.175
        case .xxxLarge: return points * 1.225
        default:
            let fontMetrics = UIFontMetrics(forTextStyle: style)
            let reference = UITraitCollection(preferredContentSizeCategory: .extraExtraExtraLarge)
            let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
            let referencePoints = fontMetrics.scaledValue(for: points, compatibleWith: reference)
            let accessibilityPoints = fontMetrics.scaledValue(for: points, compatibleWith: traits)
            return points * 1.225 * accessibilityPoints / referencePoints
        }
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
