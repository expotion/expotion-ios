import SwiftUI
import WidgetKit

struct WidgetStats: View {
    let nutrition: NutritionSnapshot
    let tall: Bool
    let scale: CGFloat

    var body: some View {
        let diameter = (tall ? 96 : 80) * scale
        return HStack(spacing: 16 * scale) {
            CalorieRing(nutrition: nutrition, compact: false,
                        lineWidth: tall ? diameter * CalorieRing.homeStrokeRatio : nil)
                .frame(width: diameter, height: diameter)
            WidgetMacros(nutrition: nutrition, style: .home, spacing: (tall ? 10 : 4) * scale)
        }
    }
}

struct WidgetPlusIcon: View {
    let tall: Bool

    var body: some View {
        Image(systemName: "plus.circle")
            .font(.system(size: tall ? 24 : 21, weight: .regular))
            .foregroundStyle(.green).accessibilityHidden(true)
    }
}

struct WidgetAction: View {
    let route: NutritionShortcut
    let symbol: String
    let title: String

    init(_ route: NutritionShortcut, _ symbol: String, _ title: String) {
        self.route = route
        self.symbol = symbol
        self.title = title
    }

    var body: some View {
        Link(destination: route.url) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium))
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.primary.opacity(0.07), in: Circle())
        }.aspectRatio(1, contentMode: .fit).accessibilityLabel(title)
    }
}
