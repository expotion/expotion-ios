import ExpotionDesign
import SwiftUI

struct RoutineProgress: View {
    let model: RoutineModel
    @Binding var period: RoutinePeriod
    @Environment(\.expUsesLargeLayout) private var large

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoutineChart(points: model.chartPoints, period: period, anchor: min(model.calendar.startOfDay(for: model.selectedDay), model.today)) {
                periodControl
            }
            .id(period)
            if model.history.loading {
                ProgressView(L("Загружаем историю"))
                    .expFont(.caption)
            } else if let historyError = model.history.errorMessage {
                let layout = large ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                layout {
                    Text(historyError).expFont(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !large { Spacer() }
                    Button { model.history.retry() } label: {
                        Text(L("Повторить")).expFont(.caption, weight: .semibold)
                            .frame(minHeight: ExpCalcStyle.minimumTapSize)
                            .contentShape(Rectangle())
                    }
                }
            }
        }
    }

    @ViewBuilder private var periodControl: some View {
        if large {
            Menu {
                Picker(L("Период"), selection: $period) {
                    ForEach(RoutinePeriod.allCases) { value in
                        Text(value.accessibleTitle).tag(value)
                    }
                }
            } label: {
                HStack {
                    Text(period.accessibleTitle)
                        .expFont(.body, weight: .medium)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    ExpSymbol("chevron.up.chevron.down").accessibilityHidden(true)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(minHeight: ExpCalcStyle.minimumTapSize)
                .background(ExpCalcStyle.canvas, in: .rect(cornerRadius: ExpCalcStyle.smallCardRadius))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Период"))
            .accessibilityValue(period.accessibleTitle)
            .accessibilityIdentifier("routine.period")
        } else {
            Picker(L("Период"), selection: $period) {
                ForEach(RoutinePeriod.allCases) { value in
                    Text(value.title).accessibilityLabel(value.accessibleTitle).tag(value)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("routine.period")
        }
    }
}
