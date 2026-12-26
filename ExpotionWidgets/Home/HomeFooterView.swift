import SwiftUI
import WidgetKit

struct HomeFooterView: View {
    let entry: HomeEntry
    private var data: HomeData { entry.data }

    var body: some View {
        if entry.footer == .water {
            HStack {
                Link(destination: NutritionShortcut.water.url) {
                    let actual = WidgetFormat.integer(data.water)
                    let goal = WidgetFormat.integer(data.waterGoal)
                    VStack(alignment: .leading) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 4) {
                                Image(systemName: "drop.fill").foregroundStyle(.blue)
                                Text(L("%@ мл", actual)).foregroundStyle(.blue)
                                Text(L("из %@ мл", goal)).foregroundStyle(.secondary)
                            }
                            .fixedSize()
                            Text(L("%@ мл", "\(actual)/\(goal)")).foregroundStyle(.blue).fixedSize()
                            Text(L("%@ мл", actual)).foregroundStyle(.blue)
                        }
                        ProgressView(value: min(1, data.water / max(data.waterGoal, 1))).tint(.blue)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L("Вода"))
                    .accessibilityValue(L("%@ мл", actual) + " " + L("из %@ мл", goal))
                }
                if #available(iOS 27, *) {
                    Button(intent: HomeDrinkIntent(day: data.day, sessionID: data.sessionID)) { drink }
                        .accessibilityLabel(L("Добавить 250 мл воды"))
                } else {
                    Link(destination: NutritionShortcut.water.url) { drink }
                        .accessibilityLabel(L("Добавить воду"))
                }
            }
        } else {
            HStack(spacing: 7) {
                if entry.footer == .search {
                    if entry.data.features?.more != false { WidgetAction(.more, "ellipsis", L("Ещё")) }
                    Link(destination: NutritionShortcut.meal.url) {
                        WidgetLabel(L("Поиск продукта"), compact: L("Поиск"))
                            .foregroundStyle(.secondary).padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            .background(.primary.opacity(0.07), in: Capsule())
                    }
                    if entry.data.features?.voice != false { WidgetAction(.voice, "mic", L("Голос")) }
                } else {
                    Link(destination: NutritionShortcut.meal.url) {
                        ViewThatFits(in: .horizontal) {
                            Label(L("Добавить приём"), systemImage: "plus").fixedSize()
                            Text(L("Добавить"))
                        }
                        .fontWeight(.semibold).foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(red: 0, green: 0.66, blue: 0.29), in: Capsule())
                    }
                    .accessibilityLabel(L("Добавить приём"))
                    if entry.data.features?.voice != false { WidgetAction(.voice, "mic", L("Голос")) }
                    if entry.data.features?.barcode != false { WidgetAction(.barcode, "barcode.viewfinder", L("Штрихкод")) }
                }
            }
        }
    }

    private var drink: some View {
        Text(L("+ 250 мл")).foregroundStyle(.blue).padding(.horizontal, 12).frame(maxHeight: .infinity)
            .background(.blue.opacity(0.12), in: Capsule())
            .fixedSize(horizontal: true, vertical: false)
    }
}
