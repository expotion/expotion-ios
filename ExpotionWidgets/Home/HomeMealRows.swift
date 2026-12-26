import SwiftUI
import WidgetKit

struct HomeMealRows: View {
    let meals: [HomeMeal]
    let tall: Bool

    var body: some View {
        VStack(spacing: 0) {
            ForEach(meals.indices, id: \.self) { i in
                let meal = meals[i]
                let amount = meal.names.isEmpty ? L("Нет записей") : L("%@ ккал", WidgetFormat.integer(meal.calories))
                if i > 0 { Divider() }
                Link(destination: HomeEntry.routes[i].url) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(HomeEntry.names[i]).widgetFont(tall ? 16 : 14, upTo: 19, weight: .semibold)
                            if tall {
                                Text(meal.names.isEmpty ? L("Нет записей") : meal.names.joined(separator: ", "))
                                    .widgetFont(13, upTo: 16)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 4)
                        if !meal.names.isEmpty {
                            Text(amount).monospacedDigit().minimumScaleFactor(0.8)
                        } else if !tall { Text(amount).foregroundStyle(.secondary) }
                        WidgetPlusIcon(tall: tall)
                    }
                    .frame(maxHeight: .infinity).contentShape(Rectangle())
                }
                .accessibilityLabel(L("Добавить продукт · %@", HomeEntry.names[i]))
                .accessibilityValue(tall && !meal.names.isEmpty ? ([amount] + meal.names).joined(separator: ", ") : amount)
            }
        }
    }
}
