import ExpotionDesign
import SwiftUI

struct SettingsDetail: View {
    let title: String
    let icon: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ExpSymbol(icon, weight: .medium)
                .frame(width: 26, alignment: .center)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .foregroundStyle(.primary)
                Text(detail)
                    .expFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}
