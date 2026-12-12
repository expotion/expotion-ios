import SwiftUI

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
    static let standardIconSize: CGFloat = 17
    static let largeIconSize: CGFloat = 22
    static let minimumTapSize: CGFloat = 44
    static let composerSpacing: CGFloat = 8
    static let composerMaximumWidth: CGFloat = 680
    static let cardPadding: CGFloat = 20
    static let surfaceBorder = Color.primary.opacity(0.055)
}

extension ExpCalcStyle {
    static let canvas = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.13, alpha: 1) : .white })
    static let green = Color(red: 0.086, green: 0.638, blue: 0.29)
    static let orange = Color(red: 0.96, green: 0.55, blue: 0.15)
    static let purple = Color(red: 0.54, green: 0.36, blue: 0.96)
    static let greenGradient = LinearGradient(colors: [Color(red: 0.13, green: 0.77, blue: 0.37), green], startPoint: .topLeading, endPoint: .bottomTrailing)
}
