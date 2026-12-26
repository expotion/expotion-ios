import ExpotionDesign
import SwiftUI

/// The inline navigation bar can't wrap a magnified title. Keep its back
/// navigation and show the full heading in the scrollable list instead.
struct SettingsList<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @Environment(\.expUsesLargeLayout) private var large

    var body: some View {
        List {
            if large {
                Text(title)
                    .expFont(.title2, weight: .bold)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .listRowInsets(.init(top: 0, leading: 0, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            content()
        }
        .listStyle(.insetGrouped)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(removing: large ? .title : nil)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
    }
}

/// Give the description the full row width when the icon and the native
/// switch would leave only a few characters per line.
struct SettingsToggle: View {
    let title: String
    var icon: String? = nil
    var color: Color = .blue
    @Binding var isOn: Bool
    @Environment(\.expUsesLargeLayout) private var large

    var body: some View {
        if large {
            Toggle(isOn: $isOn) {
                HStack(spacing: 12) {
                    if let icon { SettingIcon(symbol: icon, color: color) }
                    Text(title)
                        .expFont(.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.vertical, 6)
            .frame(minHeight: 52)
            .accessibilityLabel(title)
        } else {
            Toggle(isOn: $isOn) {
                if let icon {
                    ProfileSettingRow(title: title, icon: icon, color: color)
                } else {
                    Text(title).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

}

struct SettingsDetail: View {
    let title: String
    let icon: String
    let detail: String
    var color: Color = .blue
    @Environment(\.expUsesLargeLayout) private var large

    var body: some View {
        let layout = large
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            SettingIcon(symbol: icon, color: color)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .foregroundStyle(.primary)
                Text(detail)
                    .expFont(.caption)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}

struct SettingIcon: View {
    let symbol: String
    let color: Color
    @Environment(\.expUsesLargeLayout) private var large

    var body: some View {
        Image(systemName: symbol)
            .symbolRenderingMode(.monochrome)
            .font(.system(size: large ? 21 : 16, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: large ? 40 : 30, height: large ? 40 : 30)
            .background(color.gradient, in: .rect(cornerRadius: large ? 10 : 7))
            .accessibilityHidden(true)
    }
}
