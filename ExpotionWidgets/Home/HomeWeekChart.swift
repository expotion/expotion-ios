import SwiftUI
import WidgetKit

struct HomeWeekChart: View {
    let date: Date
    let week: [Double?]

    var body: some View {
        let logged = week.compactMap { $0 }
        let maxValue = max(1, logged.max() ?? 0)
        return VStack(spacing: 3) {
            Divider()
            HStack {
                Text(L("За 7 дней")).fontWeight(.semibold)
                Spacer()
                if logged.isEmpty {
                    Text(L("Нет записей")).foregroundStyle(.secondary)
                } else {
                    let average = WidgetFormat.integer(logged.reduce(0, +) / Double(logged.count))
                    WidgetLabel(L("В среднем %@ ккал", average), compact: L("%@ ккал", average))
                        .foregroundStyle(.secondary)
                }
            }
            .widgetFont(12, upTo: 16)
            .accessibilityElement(children: .combine)
            HStack(spacing: 8) {
                ForEach(week.indices, id: \.self) { i in
                    let value = week[i]
                    VStack(spacing: 2) {
                        GeometryReader { geo in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(i == week.indices.last && value != nil ? Color.green : Color.secondary.opacity(0.22))
                                .frame(width: geo.size.width * 0.7, height: max(2, geo.size.height * (value ?? 0) / maxValue))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        }
                        Text(WidgetFormat.weekday(i, ending: date))
                            .widgetFont(10, upTo: 13).foregroundStyle(.secondary)
                    }.accessibilityElement(children: .ignore).accessibilityLabel(WidgetFormat.weekday(i, ending: date))
                        .accessibilityValue(value.map { L("%@ ккал", WidgetFormat.integer($0)) } ?? L("Нет записей"))
                }
            }
        }
    }
}
