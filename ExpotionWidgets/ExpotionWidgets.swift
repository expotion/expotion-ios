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
        ViewThatFits(in: .vertical) {
            let rectangular = family == .accessoryRectangular
            VStack(spacing: 4) {
                Image(systemName: "pause.circle")
                    .font(.system(size: rectangular ? 16 : 24))
                if family != .accessoryCircular { message }
            }
            message
        }
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Виджеты выключены"))
    }

    private var message: some View {
        Text(L("Виджеты выключены"))
            .widgetFont(12, upTo: family == .accessoryRectangular ? 17 : 23, weight: .medium)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 6)
    }
}
