import ExpotionDesign
import SwiftUI

struct MealPopup<Content: View>: View {
    @Environment(\.expUsesLargeLayout) private var large
    let title: String
    let subtitle: String
    let close: () -> Void
    var closeID: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                if !large { heading }
                Spacer(minLength: 0)
                let closeButton = ExpIconButton(title: L("Закрыть"), icon: "xmark", size: 44, action: close)
                if let closeID {
                    closeButton.accessibilityIdentifier(closeID)
                } else {
                    closeButton
                }
            }
            .padding(.horizontal, large ? 16 : 24)
            .padding(.vertical, large ? 6 : 17)
            if !large { Divider() }
            ScrollView {
                VStack(spacing: large ? 16 : 8) {
                    if large { heading.frame(maxWidth: .infinity, alignment: .leading) }
                    content
                }
                .padding(.horizontal, large ? 16 : 24)
                .padding(.top, large ? 4 : 24)
                .padding(.bottom, 24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).expFont(.title2, weight: .semibold)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle).expFont(.subheadline).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    func mealCard() -> some View {
        expCard(padding: 12, radius: 13)
    }
}
