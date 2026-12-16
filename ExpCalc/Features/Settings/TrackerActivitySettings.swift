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
                    ProfileSettingRow(title: L("Постоянный эфир"), icon: "waveform.path", color: .pink)
                }
                .tint(ExpCalcStyle.green)
                .accessibilityIdentifier("profile.nutritionActivity")
                if !isEnabled {
                    Button(action: surfaces.activateNow) {
                        HStack {
                            Text(L("Активировать сейчас"))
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
                     ? L("Если эфир закроется, приложение восстановит его автоматически, как только станет активным.")
                     : L("Запустите эфир один раз, чтобы видеть дневную цель на экране блокировки и в Dynamic Island."))
                if let error = surfaces.error { Text(error) }
            }
            .disabled(!features.fullAccess)

            Section(L("Отображение")) {
                NavigationLink {
                    TrackerActivityLayoutSettings(showsRoutine: showsRoutine)
                } label: {
                    SettingsDetail(
                        title: L("Содержимое эфира"), icon: "rectangle.split.3x1",
                        detail: showsRoutine ? L("Калории и рутина") : L("Калории и БЖУ")
                    )
                }
                NavigationLink {
                    TrackerLockScreenWidgets()
                } label: {
                    SettingsDetail(
                        title: L("Виджеты"), icon: "lock",
                        detail: L("Добавляются на экран блокировки через iOS.")
                    )
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L("Эфир активности"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
    }
}

private struct TrackerActivityLayoutSettings: View {
    let showsRoutine: Bool

    var body: some View {
        List {
            Section(L("Текущий макет")) {
                SettingsDetail(
                    title: L("Калории"), icon: "chart.pie",
                    detail: L("Слева отображается кольцо выполнения цели по калориям.")
                )
                SettingsDetail(
                    title: showsRoutine ? L("Рутина") : L("БЖУ"),
                    icon: showsRoutine ? "checklist" : "chart.bar",
                    detail: showsRoutine
                        ? L("В центре отображаются до четырёх незакрытых целей на сегодня.")
                        : L("В центре отображается прогресс по белкам, жирам и углеводам.")
                )
                SettingsDetail(
                    title: L("Быстрые действия"), icon: "barcode.viewfinder",
                    detail: L("Справа доступны действия для записи приёма пищи.")
                )
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L("Содержимое эфира"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}

private struct TrackerLockScreenWidgets: View {
    var body: some View {
        List {
            Section {
                Text(L("Удерживай экран блокировки, выбери «Настроить», затем нажми на область виджетов."))
                    .foregroundStyle(.secondary)
            }

            Section("Expotion") {
                SettingsDetail(title: L("Сводка"), icon: "rectangle.split.3x1", detail: L("Калории и прогресс по белкам, жирам и углеводам."))
                SettingsDetail(title: L("Рутина"), icon: "checklist", detail: L("До трёх незакрытых целей дня в отдельном широком виджете."))
                SettingsDetail(title: L("Калории"), icon: "chart.pie", detail: L("Кольцо выполнения дневной цели."))
                SettingsDetail(title: L("Добавить приём"), icon: "plus.circle", detail: L("Быстрый переход к записи еды."))
                SettingsDetail(title: L("Штрихкод"), icon: "barcode.viewfinder", detail: L("Быстрый переход к камере сканера."))
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L("Виджеты"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}
