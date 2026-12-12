import SwiftUI

public extension View {
    private func expSurface(radius: CGFloat) -> some View {
        background(ExpCalcStyle.surface, in: .rect(cornerRadius: radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(ExpCalcStyle.surfaceBorder)
                    .allowsHitTesting(false)
            }
    }

    func expInputSurface() -> some View {
        self.expFont(.body)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .frame(minHeight: ExpCalcStyle.fieldHeight)
            .expSurface(radius: ExpCalcStyle.smallCardRadius)
    }

    func expCard(
        padding: CGFloat = ExpCalcStyle.cardPadding,
        horizontalPadding: CGFloat? = nil,
        radius: CGFloat = ExpCalcStyle.largeCardRadius
    ) -> some View {
        self.padding(.vertical, padding)
            .padding(.horizontal, horizontalPadding ?? padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .expSurface(radius: radius)
    }
}
