import ExpotionDesign
import SwiftUI

struct TrackerActivitySettings: View {
    @Environment(\.featureAccess) private var features
    @Binding var isEnabled: Bool
    let showsRoutine: Bool
    let surfaces: NutritionSurfaces

    var body: some View {
        List {
            Section {
                Toggle(isOn: $isEnabled) {
                    ProfileSettingRow(title: "Постоянный эфир", icon: "waveform.path", color: .pink)
                }
                .tint(ExpCalcStyle.green)
                .accessibilityIdentifier("profile.nutritionActivity")
                if !isEnabled {
                    Button(action: surfaces.activateNow) {
                        HStack {
                            Text("Активировать сейчас")
                            Spacer()
                            if surfaces.starting {
                                ProgressView()
                            } else if surfaces.activityID != nil {
                                Image(systemName: "checkmark.circle.fill")
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .tint(ExpCalcStyle.green)
                    .disabled(surfaces.starting || surfaces.activityID != nil)
                    .accessibilityIdentifier("profile.activateActivity")
                }
            } footer: {
                Text(isEnabled
                     ? "Если эфир закроется, приложение восстановит его автоматически, как только станет активным."
                     : "Запустите эфир один раз, чтобы видеть дневную цель на экране блокировки и в Dynamic Island.")
                if let error = surfaces.error { Text(error) }
            }
            .disabled(!features.fullAccess)

            Section("Отображение") {
                NavigationLink {
                    TrackerActivityLayoutSettings(showsRoutine: showsRoutine)
                } label: {
                    SettingsDetail(
                        title: "Содержимое эфира", icon: "rectangle.split.3x1",
                        detail: showsRoutine ? "Калории и рутина" : "Калории и БЖУ"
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
    let showsRoutine: Bool

    var body: some View {
        List {
            Section("Текущий макет") {
                SettingsDetail(
                    title: "Калории", icon: "chart.pie",
                    detail: "Слева отображается кольцо выполнения цели по калориям."
                )
                SettingsDetail(
                    title: showsRoutine ? "Рутина" : "БЖУ",
                    icon: showsRoutine ? "checklist" : "chart.bar",
                    detail: showsRoutine
                        ? "В центре отображаются до четырёх незакрытых целей на сегодня."
                        : "В центре отображается прогресс по белкам, жирам и углеводам."
                )
                SettingsDetail(
                    title: "Быстрые действия", icon: "barcode.viewfinder",
                    detail: "Справа доступны действия для записи приёма пищи."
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
