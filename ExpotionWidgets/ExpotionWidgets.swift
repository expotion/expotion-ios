import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ExpotionWidgets: WidgetBundle {
    var body: some Widget {
        HomeCaloriesWidget()
        HomeWeightWidget()
        HomeDiaryWidget()
        NutritionSummaryWidget()
        AddMealWidget()
        CalorieRingWidget()
        RoutineWidget()
        BarcodeWidget()
        NutritionLiveActivity()
    }
}

struct DisabledWidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "pause.circle")
                .font(.system(size: family == .accessoryRectangular ? 16 : 24))
            if family != .accessoryCircular {
                Text(L("Виджеты выключены"))
                    .font(.caption.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 6)
            }
        }
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Виджеты выключены"))
    }
}
