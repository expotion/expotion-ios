import SwiftUI

/// Symbol sizes are in points. Dynamic Type still applies to the adjacent text.
struct ExpSymbol: View {
    let name: String
    let size: CGFloat
    let weight: Font.Weight

    nonisolated init(_ name: String, size: CGFloat = ExpCalcStyle.standardIconSize, weight: Font.Weight = .regular) {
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
    init(_ title: String, fixedSymbol: String, size: CGFloat = ExpCalcStyle.standardIconSize) {
        self.init { Text(title) } icon: { ExpSymbol(fixedSymbol, size: size) }
    }
}
