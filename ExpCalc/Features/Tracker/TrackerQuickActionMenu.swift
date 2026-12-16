import ExpotionDesign
import SwiftUI

enum TrackerQuickAction {
    case weight, recipe, product, voice, barcode
}

struct TrackerQuickActionMenu: View {
    @Environment(\.featureAccess) private var features
    @Environment(\.dynamicTypeSize) private var typeSize
    let select: (TrackerQuickAction) -> Void

    var body: some View {
        ViewThatFits(in: .vertical) {
            actionRows
            ScrollView {
                actionRows
            }
        }
        .frame(width: typeSize.isAccessibilitySize ? 280 : 258)
    }

    private var actionRows: some View {
        VStack(spacing: 0) {
            if features.weight {
                actionRow(L("Записать вес"), icon: "scalemass", action: .weight)
                if features.recipes || features.products || features.voice || features.barcode {
                    Divider().padding(.horizontal, 14).padding(.vertical, 5)
                }
            }
            if features.recipes { actionRow(L("Создать блюдо"), icon: "book.closed", action: .recipe) }
            if features.products { actionRow(L("Создать продукт"), icon: "carrot", action: .product) }
            if features.voice { actionRow(L("Заполнить голосом"), icon: "mic", action: .voice) }
            if features.barcode { actionRow(L("Отсканировать штрихкод"), icon: "barcode.viewfinder", action: .barcode) }
        }
        .padding(8)
    }

    private func actionRow(_ title: String, icon: String, action: TrackerQuickAction) -> some View {
        Button {
            select(action)
        } label: {
            HStack(spacing: 12) {
                ExpSymbol(icon, size: 18, weight: .medium)
                    .frame(width: 26)
                    .accessibilityIdentifier(icon)
                Text(title)
                    .expFont(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 51, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
