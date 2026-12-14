import ExpotionDesign
import SwiftUI

struct SettingsDetail: View {
    let title: String
    let icon: String
    let detail: String
    var color: Color = .blue

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            SettingIcon(symbol: icon, color: color)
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

struct SettingIcon: View {
    let symbol: String
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .symbolRenderingMode(.monochrome)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(color.gradient, in: .rect(cornerRadius: 7))
            .accessibilityHidden(true)
    }
}
