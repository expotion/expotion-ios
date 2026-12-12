import ExpotionDesign
import SwiftUI

struct TrackerActivitySettings: View {
    @Binding var isEnabled: Bool
    let isProMode: Bool
    let error: String?

    var body: some View {
        List {
            Section {
                Toggle("Включить эфир активности", isOn: $isEnabled)
                    .tint(ExpCalcStyle.green)
                    .accessibilityIdentifier("profile.nutritionActivity")
            } footer: {
                if isEnabled, let error {
                    Text(error)
                }
            }

            Section("Отображение") {
                NavigationLink {
                    TrackerActivityLayoutSettings(isProMode: isProMode)
                } label: {
                    SettingsDetail(
                        title: "Содержимое эфира", icon: "rectangle.split.3x1",
                        detail: isProMode ? "Калории и рутина" : "Калории и БЖУ"
                    )
                }
                NavigationLink {
                    TrackerLockScreenWidgets()
                } label: {
                    SettingsDetail(
                        title: "Виджеты", icon: "lock",
                        detail: "Добавляются на экран блокировки через iOS."
                    )
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Эфир активности")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
    }
}

private struct TrackerActivityLayoutSettings: View {
    let isProMode: Bool

    var body: some View {
        List {
            Section("Текущий макет") {
                SettingsDetail(
                    title: "Калории", icon: "chart.pie",
                    detail: "Слева отображается кольцо выполнения цели по калориям."
                )
                SettingsDetail(
                    title: isProMode ? "Рутина" : "БЖУ",
                    icon: isProMode ? "checklist" : "chart.bar",
                    detail: isProMode
                        ? "В центре отображаются до четырёх незакрытых целей на сегодня."
                        : "В центре отображается прогресс по белкам, жирам и углеводам."
                )
                SettingsDetail(
                    title: "Быстрые действия", icon: "barcode.viewfinder",
                    detail: "Справа можно открыть сканер или записать приём пищи."
                )
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Содержимое эфира")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}

private struct TrackerLockScreenWidgets: View {
    var body: some View {
        List {
            Section {
                Text("Удерживай экран блокировки, выбери «Настроить», затем нажми на область виджетов.")
                    .foregroundStyle(.secondary)
            }

            Section("Expotion") {
                SettingsDetail(title: "Сводка", icon: "rectangle.split.3x1", detail: "Калории и прогресс по белкам, жирам и углеводам.")
                SettingsDetail(title: "Рутина", icon: "checklist", detail: "До трёх незакрытых целей дня в отдельном широком виджете.")
                SettingsDetail(title: "Калории", icon: "chart.pie", detail: "Кольцо выполнения дневной цели.")
                SettingsDetail(title: "Добавить приём", icon: "plus.circle", detail: "Быстрый переход к записи еды.")
                SettingsDetail(title: "Штрихкод", icon: "barcode.viewfinder", detail: "Быстрый переход к камере сканера.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Виджеты")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}
