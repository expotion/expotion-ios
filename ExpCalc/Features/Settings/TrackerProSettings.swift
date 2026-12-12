import ExpotionDesign
import SwiftUI

struct TrackerProSettings: View {
    @Binding var isEnabled: Bool

    var body: some View {
        List {
            Section {
                Toggle("Включить режим эксперта", isOn: $isEnabled)
                    .tint(ExpCalcStyle.green)
                    .accessibilityIdentifier("tracker.proMode")
            }

            Section("Возможности") {
                SettingsDetail(
                    title: "Вес в течение дня", icon: "scalemass",
                    detail: "Записывай вес несколько раз в день и указывай время каждого замера. На дневном графике видно, как менялся вес."
                )
                SettingsDetail(
                    title: "Рутина", icon: "checklist",
                    detail: "Дневные списки целей, отметки и график выполнения."
                )
                SettingsDetail(
                    title: "Быстрые действия", icon: "ellipsis.circle",
                    detail: "Поиск еды, сканер и голосовой ввод на главном экране."
                )
                SettingsDetail(
                    title: "Рутина в эфире", icon: "waveform.path",
                    detail: "Когда эфир включён, в его центре видны ближайшие незакрытые цели дня."
                )
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Режим эксперта")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
    }
}
