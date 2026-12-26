import ExpotionDesign
import SwiftUI

struct RoutineProgress: View {
    let model: RoutineModel
    @Binding var period: RoutinePeriod

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoutineChart(points: model.chartPoints, period: period, anchor: min(model.calendar.startOfDay(for: model.selectedDay), model.today)) {
                Picker(L("Период"), selection: $period) {
                    ForEach(RoutinePeriod.allCases) { value in
                        Text(value.title).accessibilityLabel(value.accessibleTitle).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("routine.period")
            }
            .id(period)
            if model.history.loading {
                ProgressView(L("Загружаем историю"))
                    .expFont(.caption)
            } else if let historyError = model.history.errorMessage {
                HStack {
                    Text(historyError).expFont(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("Повторить")) { model.history.retry() }.expFont(.caption, weight: .semibold)
                }
            }
        }
    }
}
