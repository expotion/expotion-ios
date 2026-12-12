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
