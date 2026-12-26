import ExpotionDesign
import SwiftUI

struct MealPopup<Content: View>: View {
    let title: String
    let subtitle: String
    let close: () -> Void
    var closeID: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).expFont(.title2, weight: .semibold)
                        .accessibilityAddTraits(.isHeader)
                    Text(subtitle).expFont(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                let closeButton = ExpIconButton(title: L("Закрыть"), icon: "xmark", size: 44, action: close)
                if let closeID {
                    closeButton.accessibilityIdentifier(closeID)
                } else {
                    closeButton
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 17)
            Divider()
            ScrollView {
                content.padding(24).frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }
}

extension View {
    func mealCard() -> some View {
        expCard(padding: 12, radius: 13)
    }
}
