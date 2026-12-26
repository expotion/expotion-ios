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
                    choice(L("Быстрый"), quick: true)
                    choice(L("Обычный"), quick: false)
                }
                .listRowInsets(EdgeInsets(top: 21, leading: 14, bottom: 18, trailing: 14))
            } footer: {
                if !features.fullAccess {
                    Text(L("Быстрый поиск доступен после подтверждения подписки в Telegram."))
                }
            }

            Section {
                SettingsDetail(title: L("Быстрый"), icon: "magnifyingglass",
                               detail: L("Поле поиска внизу дневника всегда под рукой. Коснитесь его, чтобы сразу найти продукт. Вкладки будут вверху."))
            }
            Section {
                SettingsDetail(title: L("Обычный"), icon: "rectangle.bottomthird.inset.filled",
                               detail: L("Внизу только вкладки. Чтобы открыть поиск, нажмите «+» у нужного приёма пищи."), color: .indigo)
            }
        }
        .listSectionSpacing(16)
        .navigationTitle(L("Поиск и меню"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
    }

    private func choice(_ title: String, quick: Bool) -> some View {
        let selected = features.usesQuickMenu == quick
        return Button {
            if !selected { account.set(\.usesQuickMenu, quick) }
        } label: {
            VStack(spacing: 13) {
                MenuPhonePreview(quick: quick, selected: selected)
                Text(title)
                    .expFont(.subheadline, weight: .medium)
                    .foregroundStyle(selected ? Color.white : .primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(selected ? Color.blue : .clear, in: Capsule())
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

private struct MenuPhonePreview: View {
    let quick: Bool
    let selected: Bool
    private var ink: Color { selected ? .blue : .gray }

    var body: some View {
        VStack(spacing: 0) {
            Capsule().frame(width: 19, height: 5)
            if quick {
                tabs.padding(.top, 10)
            } else {
                Spacer(minLength: 0)
                VStack(spacing: 4) {
                    ForEach(0..<4, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(ink.opacity(0.16))
                            .frame(width: 48, height: 16)
                            .overlay(alignment: .trailing) {
                                Image(systemName: "plus")
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.trailing, 4)
                            }
                    }
                }
            }
            Spacer(minLength: 0)
            if quick {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass").font(.system(size: 10, weight: .bold))
                    Capsule().frame(width: 22, height: 3)
                }
                .foregroundStyle(.white)
                .frame(width: 48, height: 17)
                .background(ink, in: Capsule())
            } else {
                tabs
            }
        }
        .foregroundStyle(ink)
        .padding(.top, 6)
        .padding(.bottom, 9)
        .frame(width: 64, height: 132)
        .background(ink.opacity(0.055), in: .rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(ink, lineWidth: 3)
        }
        .accessibilityHidden(true)
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            ForEach(0..<4, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 2).frame(width: 9, height: 10)
            }
        }
    }
}
