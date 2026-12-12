import SwiftUI

public struct ExpIconButton: View {
    let title: String
    let icon: String
    var size: CGFloat = ExpCalcStyle.minimumTapSize
    var color: Color = .primary
    var role: ButtonRole?
    let action: () -> Void

    public init(title: String, icon: String, size: CGFloat = ExpCalcStyle.minimumTapSize,
                color: Color = .primary, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.size = size
        self.color = color
        self.role = role
        self.action = action
    }

    public var body: some View {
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

public struct ExpPrimaryButton: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    var icon: String? = nil
    var iconOnly = false
    var diameter: CGFloat = ExpCalcStyle.addButtonSize
    let action: () -> Void

    public init(title: String, icon: String? = nil, iconOnly: Bool = false,
                diameter: CGFloat = ExpCalcStyle.addButtonSize, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.iconOnly = iconOnly
        self.diameter = diameter
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    ExpSymbol(icon, size: iconOnly ? ExpCalcStyle.largeIconSize : ExpCalcStyle.standardIconSize, weight: .semibold)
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
