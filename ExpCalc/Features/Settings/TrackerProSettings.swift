import ExpotionDesign
import SwiftUI

struct TrackerProSettings: View {
    let activityEnabled: Bool
    @Environment(\.featureAccess) private var features

    var body: some View {
        List {
            MembershipSection(dismissible: false)
            Section {
                NavigationLink {
                    SearchMenuSettings()
                } label: {
                    ProfileSettingRow(title: "Поиск и меню", icon: "magnifyingglass", color: .blue,
                                      status: features.usesQuickMenu ? "Быстрый" : "Обычный")
                }
                .accessibilityIdentifier("feature.search")
            }
            Section {
                ForEach(DiaryOption.all) { item in
                    NavigationLink {
                        DiaryOptionView(item: item)
                    } label: {
                        ProfileSettingRow(title: item.title, icon: item.icon, color: item.color,
                                          status: status(features[keyPath: item.key]))
                    }
                    .accessibilityIdentifier("feature." + item.id)
                }
                NavigationLink(value: ProfileRoute.activitySettings) {
                    ProfileSettingRow(title: "Эфир активности", icon: "waveform.path", color: .pink,
                                      status: status(activityEnabled))
                }
                .accessibilityIdentifier("profile.activitySettings")
            }
        }
        .listSectionSpacing(16)
        .navigationTitle("Функции")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
    }

    private func status(_ enabled: Bool) -> String {
        features.fullAccess && enabled ? "Вкл." : "Выкл."
    }
}

private struct DiaryOption: Identifiable {
    let id: String
    let key: WritableKeyPath<FeatureAccess, Bool>
    let title: String
    let icon: String
    let color: Color
    let benefit: String
    let detail: String

    @MainActor static let all: [Self] = [
        .init(id: "weight", key: \.weight, title: "Вес", icon: "scalemass.fill", color: .indigo,
              benefit: "Динамика веса", detail: "Записывайте замеры и сравнивайте их на графике. В истории можно изменить вес и дату замера."),
        .init(id: "routine", key: \.routine, title: "Рутина", icon: "checklist", color: .green,
              benefit: "План на день", detail: "Соберите повторяющиеся действия в список. Отмечайте выполненное в приложении или прямо в виджете."),
        .init(id: "voice", key: \.voice, title: "Распознавание голоса", icon: "mic.fill", color: .orange,
              benefit: "Запись без клавиатуры", detail: "Нажмите на микрофон и назовите продукты и порции. Проверьте список перед добавлением в дневник."),
        .init(id: "barcode", key: \.barcode, title: "Сканер штрихкода", icon: "barcode.viewfinder", color: .teal,
              benefit: "Поиск по упаковке", detail: "Наведите камеру на штрихкод. Если продукт есть в базе, останется указать порцию."),
        .init(id: "recipes", key: \.recipes, title: "Блюда", icon: "book.closed.fill", color: .purple,
              benefit: "Свои рецепты", detail: "Укажите ингредиенты и их вес один раз. В следующий раз добавьте готовое блюдо целиком или выберите порцию."),
        .init(id: "products", key: \.products, title: "Свои продукты", icon: "carrot.fill", color: .red,
              benefit: "Собственная база", detail: "Создавайте продукты по данным с упаковки и задавайте привычные порции в граммах.")
    ]
}

private struct DiaryOptionView: View {
    let item: DiaryOption
    @Environment(AccountSettings.self) private var account
    @Environment(\.featureAccess) private var features

    var body: some View {
        List {
            Section {
                Toggle(isOn: binding(item.key)) {
                    ProfileSettingRow(title: item.title, icon: item.icon, color: item.color)
                }
                .accessibilityIdentifier("feature." + item.id)
                if item.id == "weight", features.weight {
                    Toggle("Указывать время замера", isOn: binding(\.expert))
                }
            } footer: {
                if !features.fullAccess { Text("Подтвердите участие в группе Expotion в разделе «Функции».") }
            }
            .disabled(!features.fullAccess)
            Section {
                SettingsDetail(title: item.benefit, icon: item.icon, detail: item.detail, color: item.color)
            }
        }
        .tint(ExpCalcStyle.green)
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private func binding(_ key: WritableKeyPath<FeatureAccess, Bool>) -> Binding<Bool> {
        Binding(get: { features[keyPath: key] }, set: { account.set(key, $0) })
    }
}
