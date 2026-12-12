import SwiftUI

struct DiaryCalendarSheet: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var day: Date
    let close: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Дата").expFont(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                ExpIconButton(title: "Закрыть календарь", icon: "xmark", action: close)
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)

            ScrollView {
                DatePicker("Дата", selection: $day, in: ...Date.now, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .environment(\.locale, Locale(identifier: "ru_RU"))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("diary.datePicker")
            }
            .scrollBounceBehavior(.basedOnSize)
            .padding(.horizontal, 20)

            Button("Сегодня") { day = .now; close() }
                .buttonStyle(.glass)
                .tint(.primary)
                .padding(.bottom, 16)
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(510), .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
    }
}

/// Symbol sizes are in points. Dynamic Type still applies to the adjacent text.
struct ExpSymbol: View {
    let name: String
    let size: CGFloat
    let weight: Font.Weight

    init(_ name: String, size: CGFloat = 17, weight: Font.Weight = .regular) {
        self.name = name
        self.size = size
        self.weight = weight
    }

    var body: some View {
        Image(systemName: name)
            .font(.system(size: size, weight: weight))
    }
}

extension Label where Title == Text, Icon == ExpSymbol {
    init(_ title: String, fixedSymbol: String, size: CGFloat = 17) {
        self.init { Text(title) } icon: { ExpSymbol(fixedSymbol, size: size) }
    }
}

struct ExpIconButton: View {
    let title: String
    let icon: String
    var size: CGFloat = 44
    var color: Color = .primary
    var role: ButtonRole?
    let action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            ExpSymbol(icon, weight: .semibold)
                .foregroundStyle(color)
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(title)
    }
}

struct ExpPrimaryButton: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    var icon: String? = nil
    var iconOnly = false
    var diameter: CGFloat = ExpCalcStyle.addButtonSize
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    ExpSymbol(icon, size: iconOnly ? 22 : 17, weight: .semibold)
                }
                if !iconOnly {
                    Text(title).expFont(.headline, weight: .semibold)
                }
            }
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, iconOnly ? 0 : 16)
            .frame(
                minWidth: iconOnly ? diameter : 0,
                maxWidth: iconOnly ? diameter : .infinity,
                minHeight: diameter
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(
            .regular.tint(ExpCalcStyle.green.opacity(isEnabled ? 1 : 0.42)).interactive(isEnabled),
            in: .capsule
        )
        .accessibilityLabel(title)
    }
}

struct DiaryProgressBar<Fill: ShapeStyle>: View {
    let fraction: Double
    let color: Fill

    var body: some View {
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

enum ExpCalcStyle {
    static let searchControlSize: CGFloat = 48
    static let addButtonSize: CGFloat = 52
    static let composerScrollInset: CGFloat = 72
    static let dayControlSize: CGFloat = 32
    static let smallCardRadius: CGFloat = 12
    static let mediumCardRadius: CGFloat = 16
    static let largeCardRadius: CGFloat = 20
    static let fieldHeight: CGFloat = 48
    static let productCardSpacing: CGFloat = 8
    static let diaryCardContentInset: CGFloat = 20
    static let canvas = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.13, alpha: 1) : .white })
    static let green = Color(red: 0.086, green: 0.638, blue: 0.29)
    static let orange = Color(red: 0.96, green: 0.55, blue: 0.15)
    static let purple = Color(red: 0.54, green: 0.36, blue: 0.96)
    static let greenGradient = LinearGradient(colors: [Color(red: 0.13, green: 0.77, blue: 0.37), green], startPoint: .topLeading, endPoint: .bottomTrailing)
}

enum ExpTextStyle {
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

    func size(at typeSize: DynamicTypeSize) -> CGFloat {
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

extension View {
    func expFont(_ style: ExpTextStyle, weight: Font.Weight? = nil, design: Font.Design = .default) -> some View {
        modifier(ExpFontModifier(style: style, weight: weight ?? (style == .headline ? .semibold : .regular), design: design))
    }

    func expInputSurface() -> some View {
        self.expFont(.body)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .frame(minHeight: ExpCalcStyle.fieldHeight)
            .background(ExpCalcStyle.surface, in: .rect(cornerRadius: ExpCalcStyle.smallCardRadius))
            .overlay {
                RoundedRectangle(cornerRadius: ExpCalcStyle.smallCardRadius)
                    .strokeBorder(Color.primary.opacity(0.055))
                    .allowsHitTesting(false)
            }
    }

    func expCard(
        padding: CGFloat = 20,
        horizontalPadding: CGFloat? = nil,
        radius: CGFloat = ExpCalcStyle.largeCardRadius
    ) -> some View {
        self.padding(.vertical, padding)
            .padding(.horizontal, horizontalPadding ?? padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ExpCalcStyle.surface, in: .rect(cornerRadius: radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius).strokeBorder(Color.primary.opacity(0.055))
                    .allowsHitTesting(false)
            }
    }
}
