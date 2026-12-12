import SwiftUI

public enum ExpCalcStyle {
    public static let searchControlSize: CGFloat = 48
    public static let addButtonSize: CGFloat = 52
    public static let composerScrollInset: CGFloat = 72
    public static let dayControlSize: CGFloat = 32
    public static let smallCardRadius: CGFloat = 12
    public static let mediumCardRadius: CGFloat = 16
    public static let largeCardRadius: CGFloat = 20
    public static let fieldHeight: CGFloat = 48
    public static let productCardSpacing: CGFloat = 8
    public static let diaryCardContentInset: CGFloat = 20
    public static let standardIconSize: CGFloat = 17
    public static let largeIconSize: CGFloat = 22
    public static let minimumTapSize: CGFloat = 44
    public static let composerSpacing: CGFloat = 8
    public static let composerMaximumWidth: CGFloat = 680
    public static let cardPadding: CGFloat = 20
    public static let surfaceBorder = Color.primary.opacity(0.055)
}

public extension ExpCalcStyle {
    static let canvas = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.13, alpha: 1) : .white })
    static let green = Color(red: 0.086, green: 0.638, blue: 0.29)
    static let orange = Color(red: 0.96, green: 0.55, blue: 0.15)
    static let purple = Color(red: 0.54, green: 0.36, blue: 0.96)
    static let greenGradient = LinearGradient(colors: [Color(red: 0.13, green: 0.77, blue: 0.37), green], startPoint: .topLeading, endPoint: .bottomTrailing)
}
