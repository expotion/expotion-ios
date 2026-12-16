import SwiftUI
import WidgetKit

struct HomeFooterView: View {
    let entry: HomeEntry
    private var data: HomeData { entry.data }

    var body: some View {
        if entry.footer == .water {
            HStack {
                Link(destination: NutritionShortcut.water.url) {
                    VStack(alignment: .leading) {
                        HStack(spacing: 4) {
                            Image(systemName: "drop.fill").foregroundStyle(.blue)
                            Text(L("%@ мл", WidgetFormat.integer(data.water))).foregroundStyle(.blue)
                            Text(L("из %@ мл", WidgetFormat.integer(data.waterGoal))).foregroundStyle(.secondary)
                        }
                        ProgressView(value: min(1, data.water / max(data.waterGoal, 1))).tint(.blue)
                    }
                }
                if #available(iOS 27, *) {
                    Button(intent: HomeDrinkIntent(day: data.day, sessionID: data.sessionID)) { drink }
                } else { Link(destination: NutritionShortcut.water.url) { drink } }
            }
        } else {
            HStack(spacing: 7) {
                if entry.footer == .search {
                    if entry.data.features?.more != false { WidgetAction(.more, "ellipsis", L("Ещё")) }
                    Link(destination: NutritionShortcut.meal.url) {
                        Text(L("Поиск продукта")).foregroundStyle(.secondary).padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            .background(.primary.opacity(0.07), in: Capsule())
                    }
                    if entry.data.features?.voice != false { WidgetAction(.voice, "mic", L("Голос")) }
                } else {
                    Link(destination: NutritionShortcut.meal.url) {
                        Label(L("Добавить приём"), systemImage: "plus").fontWeight(.semibold).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color(red: 0, green: 0.66, blue: 0.29), in: Capsule())
                    }
                    if entry.data.features?.voice != false { WidgetAction(.voice, "mic", L("Голос")) }
                    if entry.data.features?.barcode != false { WidgetAction(.barcode, "barcode.viewfinder", L("Штрихкод")) }
                }
            }
        }
    }

    private var drink: some View {
        Text(L("+ 250 мл")).foregroundStyle(.blue).padding(.horizontal, 12).frame(maxHeight: .infinity)
            .background(.blue.opacity(0.12), in: Capsule())
    }
}
