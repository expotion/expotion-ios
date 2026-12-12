import SwiftUI

struct WaterVessel: Shape {
    let preset: WaterPreset

    func path(in rect: CGRect) -> Path {
        var path = Path()
        switch preset {
        case .small:
            path.move(to: CGPoint(x: 3, y: 10))
            path.addLine(to: CGPoint(x: 18, y: 10))
            path.addQuadCurve(to: CGPoint(x: 11, y: 22), control: CGPoint(x: 18, y: 22))
            path.addQuadCurve(to: CGPoint(x: 3, y: 10), control: CGPoint(x: 3, y: 22))
            path.move(to: CGPoint(x: 18, y: 12))
            path.addCurve(to: CGPoint(x: 17, y: 18), control1: CGPoint(x: 26, y: 10), control2: CGPoint(x: 26, y: 18))
            path.move(to: CGPoint(x: 1, y: 25))
            path.addLine(to: CGPoint(x: 27, y: 25))
        case .glass:
            path.move(to: CGPoint(x: 5, y: 5))
            path.addLine(to: CGPoint(x: 23, y: 5))
            path.addLine(to: CGPoint(x: 20, y: 26))
            path.addLine(to: CGPoint(x: 8, y: 26))
            path.closeSubpath()
            path.move(to: CGPoint(x: 7, y: 15))
            path.addQuadCurve(to: CGPoint(x: 21, y: 15), control: CGPoint(x: 14, y: 18))
        case .mug:
            path.addRoundedRect(in: CGRect(x: 3, y: 5, width: 16, height: 21), cornerSize: CGSize(width: 4, height: 4))
            path.move(to: CGPoint(x: 19, y: 9))
            path.addCurve(to: CGPoint(x: 19, y: 20), control1: CGPoint(x: 29, y: 7), control2: CGPoint(x: 29, y: 22))
            path.move(to: CGPoint(x: 6, y: 12))
            path.addLine(to: CGPoint(x: 16, y: 12))
        case .bottle:
            path.addRoundedRect(in: CGRect(x: 10, y: 2, width: 8, height: 4), cornerSize: CGSize(width: 1, height: 1))
            path.move(to: CGPoint(x: 10, y: 6))
            path.addLine(to: CGPoint(x: 6, y: 11))
            path.addLine(to: CGPoint(x: 6, y: 24))
            path.addQuadCurve(to: CGPoint(x: 8, y: 26), control: CGPoint(x: 6, y: 26))
            path.addLine(to: CGPoint(x: 20, y: 26))
            path.addQuadCurve(to: CGPoint(x: 22, y: 24), control: CGPoint(x: 22, y: 26))
            path.addLine(to: CGPoint(x: 22, y: 11))
            path.addLine(to: CGPoint(x: 18, y: 6))
            for y: CGFloat in [13, 21] {
                path.move(to: CGPoint(x: 6, y: y))
                path.addLine(to: CGPoint(x: 22, y: y))
            }
        }
        return path.applying(CGAffineTransform(scaleX: rect.width / 28, y: rect.height / 28))
    }
}

enum WaterPreset: Int, CaseIterable, Identifiable {
    case small = 50, glass = 100, mug = 250, bottle = 500

    var id: Int { rawValue }

    var iconSize: CGFloat {
        switch self {
        case .small: 21
        case .glass: 22
        case .mug: 26
        case .bottle: 30
        }
    }
}
