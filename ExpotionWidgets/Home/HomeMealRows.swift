import SwiftUI
import WidgetKit

struct HomeMealRows: View {
    let meals: [HomeMeal]
    let tall: Bool

    var body: some View {
        VStack(spacing: 0) {
            ForEach(meals.indices, id: \.self) { i in
                let meal = meals[i]
                if i > 0 { Divider() }
                Link(destination: HomeEntry.routes[i].url) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(HomeEntry.names[i]).font(.system(size: tall ? 16 : 14, weight: .semibold))
                            if tall {
                                Text(meal.names.isEmpty ? L("Нет записей") : meal.names.joined(separator: ", "))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 4)
                        if !meal.names.isEmpty {
                            Text(L("%@ ккал", WidgetFormat.integer(meal.calories))).layoutPriority(1)
                        } else if !tall { Text(L("Нет записей")).foregroundStyle(.secondary) }
                        WidgetPlusIcon(tall: tall)
                    }
                    .frame(maxHeight: .infinity).contentShape(Rectangle())
                    .accessibilityHint(L("Добавить продукт"))
                }
            }
        }
    }
}
