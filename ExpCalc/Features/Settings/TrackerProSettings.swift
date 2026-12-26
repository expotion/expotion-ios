import ExpotionDesign
import SwiftUI

struct TrackerProSettings: View {
    let activityEnabled: Bool
    @Environment(\.featureAccess) private var features
    @Environment(AccountSettings.self) private var account

    var body: some View {
        List {
            MembershipSection(dismissible: false)
            Section {
                NavigationLink {
                    SearchMenuSettings()
                } label: {
                    ProfileSettingRow(title: L("Поиск и меню"), icon: "magnifyingglass", color: .blue,
                                      status: features.usesQuickMenu ? L("Быстрый") : L("Обычный"))
                }
                .accessibilityIdentifier("feature.search")
            }
            Section {
                NavigationLink(value: ProfileRoute.activitySettings) {
                    ProfileSettingRow(title: L("Эфир активности"), icon: "waveform.path", color: .pink,
                                      status: status(activityEnabled))
                }
                .accessibilityIdentifier("profile.activitySettings")
            }
            Section {
                NavigationLink {
                    WeightSettings()
                } label: {
                    ProfileSettingRow(title: L("Вес"), icon: "scalemass.fill", color: .indigo,
                                      status: status(features.weight))
                }
                .accessibilityIdentifier("feature.weight")
                option(L("Вода"), "drop.fill", .blue, "water", \.water)
                option(L("Рутина"), "checklist", .green, "routine", \.routine)
                option(L("Распознавание голоса"), "mic.fill", .orange, "voice", \.voice)
                    .disabled(!RemoteFeatures.shared.voiceEnabled)
                option(L("Сканер штрихкода"), "barcode.viewfinder", .teal, "barcode", \.barcode)
                option(L("Блюда"), "book.closed.fill", .purple, "recipes", \.recipes)
                option(L("Свои продукты"), "carrot.fill", .red, "products", \.products)
                option(L("Виджеты"), "square.grid.2x2.fill", .blue, "widgets", \.widgets)
            }
        }
        .listSectionSpacing(16)
        .navigationTitle(L("Функции"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
    }

    private func option(_ title: String, _ symbol: String, _ color: Color, _ id: String,
                        _ key: WritableKeyPath<FeatureAccess, Bool>) -> some View {
        Toggle(isOn: Binding(get: { features[keyPath: key] }, set: { account.set(key, $0) })) {
            ProfileSettingRow(title: title, icon: symbol, color: color)
        }
        .tint(ExpCalcStyle.green)
        .disabled(!features.fullAccess)
        .accessibilityIdentifier("feature." + id)
    }

    private func status(_ enabled: Bool) -> String {
        features.fullAccess && enabled ? L("Вкл.") : L("Выкл.")
    }
}

private struct WeightSettings: View {
    @Environment(AccountSettings.self) private var account
    @Environment(\.featureAccess) private var features

    var body: some View {
        List {
            Section {
                Toggle(isOn: Binding(get: { features.weight }, set: { account.set(\.weight, $0) })) {
                    ProfileSettingRow(title: L("Вес"), icon: "scalemass.fill", color: .indigo)
                }
                .accessibilityIdentifier("feature.weight")
                Toggle(isOn: Binding(get: { features.expert }, set: { account.set(\.expert, $0) })) {
                    ProfileSettingRow(title: L("Замеры по часам"), icon: "clock.fill", color: .blue)
                }
                .disabled(!features.weight)
                .accessibilityIdentifier("feature.timedWeight")
            } footer: {
                Text(L("Указывайте время каждого замера, чтобы видеть изменения веса на графике за день."))
                if !features.fullAccess { Text(L("Подтвердите участие в группе Expotion в разделе «Функции».")) }
            }
            .disabled(!features.fullAccess)
            Section {
                SettingsDetail(title: L("Динамика веса"), icon: "chart.xyaxis.line",
                               detail: L("Записывайте замеры и сравнивайте их на графике. В истории можно изменить вес и дату замера."), color: .indigo)
            }
        }
        .tint(ExpCalcStyle.green)
        .navigationTitle(L("Вес"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}
