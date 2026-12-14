import ExpotionDesign
import SwiftUI

struct SearchMenuSettings: View {
    @Environment(AccountSettings.self) private var account
    @Environment(\.featureAccess) private var features
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        List {
            Section {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 24))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                layout {
                    choice("Быстрый", quick: true)
                    choice("Обычный", quick: false)
                }
                .listRowInsets(EdgeInsets(top: 10, leading: 0, bottom: 4, trailing: 0))
                .listRowBackground(Color.clear)
            } footer: {
                if !features.fullAccess {
                    Text("Быстрый поиск доступен после подтверждения подписки в Telegram.")
                }
            }

            Section {
                SettingsDetail(title: "Быстрый", icon: "magnifyingglass",
                               detail: "Поле поиска внизу дневника всегда под рукой. Коснитесь его, чтобы сразу найти продукт. Вкладки будут вверху.")
            }
            Section {
                SettingsDetail(title: "Обычный", icon: "rectangle.bottomthird.inset.filled",
                               detail: "Внизу только вкладки. Чтобы открыть поиск, нажмите «+» у нужного приёма пищи.", color: .indigo)
            }
        }
        .listSectionSpacing(16)
        .navigationTitle("Поиск и меню")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
    }

    private func choice(_ title: String, quick: Bool) -> some View {
        let selected = features.usesQuickMenu == quick
        return Button {
            if !selected { account.set(\.usesQuickMenu, quick) }
        } label: {
            VStack(spacing: 10) {
                MenuPhonePreview(quick: quick)
                Text(title)
                    .expFont(.body, weight: .medium)
                    .multilineTextAlignment(.center)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24))
                    .foregroundStyle(selected ? Color.blue : Color(uiColor: .tertiaryLabel))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(quick ? "feature.search.quick" : "feature.search.regular")
        .disabled(quick && !features.fullAccess)
    }
}

/// A compact illustration of the same diary in both layouts.
private struct MenuPhonePreview: View {
    let quick: Bool

    var body: some View {
        VStack(spacing: 7) {
            Capsule().fill(.primary).frame(width: 31, height: 8)
            if quick { tabs }
            HStack(spacing: 5) {
                stroke(36, height: 5)
                Spacer()
                Image(systemName: "chevron.left")
                Image(systemName: "calendar")
                Image(systemName: "chevron.right")
            }
            .font(.system(size: 7, weight: .semibold))
            .padding(.horizontal, 3)

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        stroke(23)
                        stroke(34, height: 8, opacity: 0.45)
                        stroke(39)
                    }
                    Spacer()
                    Circle()
                        .stroke(.quaternary, lineWidth: 3)
                        .overlay {
                            Circle().trim(from: 0, to: 0.67)
                                .stroke(ExpCalcStyle.green, style: .init(lineWidth: 3, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        .frame(width: 24, height: 24)
                }
                HStack(spacing: 4) {
                    ForEach([ExpCalcStyle.green, .orange, .purple], id: \.self) { color in
                        Capsule().fill(color.opacity(0.7)).frame(height: 3)
                    }
                }
            }
            .padding(8)
            .background(ExpCalcStyle.surface, in: RoundedRectangle(cornerRadius: 9))

            VStack(spacing: 0) {
                meal("sunrise.fill", color: .orange, width: 35)
                meal("sun.max.fill", color: .yellow, width: 27)
                meal("moon.fill", color: .indigo, width: 31)
                if !quick { meal("carrot.fill", color: .green, width: 36) }
            }
            .background(ExpCalcStyle.surface, in: RoundedRectangle(cornerRadius: 9))

            Spacer(minLength: 0)
            if quick {
                HStack(spacing: 4) {
                    Image(systemName: "ellipsis").frame(width: 16, height: 16)
                        .background(ExpCalcStyle.surface, in: Circle())
                    HStack(spacing: 2) {
                        Image(systemName: "magnifyingglass")
                        stroke(18)
                        Spacer(minLength: 0)
                        Image(systemName: "barcode.viewfinder")
                    }
                    .padding(.horizontal, 5)
                    .frame(height: 16)
                    .background(ExpCalcStyle.surface, in: Capsule())
                    Image(systemName: "mic.fill").frame(width: 16, height: 16)
                        .background(ExpCalcStyle.surface, in: Circle())
                }
                .font(.system(size: 7, weight: .semibold))
            } else {
                tabs
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .frame(width: 112, height: 221)
        .background(ExpCalcStyle.canvas, in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(.primary.opacity(0.8), lineWidth: 2)
        }
        .accessibilityHidden(true)
    }

    private var tabs: some View {
        HStack(spacing: quick ? 0 : 4) {
            ForEach(TrackerTab.allCases, id: \.self) { tab in
                let selected = tab == .diary
                Image(systemName: tab.icon)
                    .symbolVariant(selected ? .fill : .none)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(selected ? ExpCalcStyle.green : Color.primary)
                    .frame(width: 18, height: 18)
                    .background(selected ? ExpCalcStyle.green.opacity(0.14) : .clear, in: Circle())
            }
        }
        .padding(2)
        .background(ExpCalcStyle.surface, in: Capsule())
    }

    private func meal(_ symbol: String, color: Color, width: CGFloat) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 10)
            stroke(width)
            Spacer()
            Image(systemName: "plus").foregroundStyle(ExpCalcStyle.green)
        }
        .font(.system(size: 8, weight: .semibold))
        .padding(.horizontal, 7)
        .frame(height: 19)
    }

    private func stroke(_ width: CGFloat, height: CGFloat = 3, opacity: Double = 0.22) -> some View {
        Capsule().fill(.primary.opacity(opacity)).frame(width: width, height: height)
    }
}
