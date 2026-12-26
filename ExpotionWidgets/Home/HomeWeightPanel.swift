import SwiftUI
import WidgetKit

struct HomeWeightPanel: View {
    let entry: HomeEntry

    var body: some View {
        let series = entry.data.weightSeries(entry.weightPeriod)
        let values = series.compactMap { $0 }
        let untimed = entry.weightPeriod == .day && values.isEmpty ? entry.data.weights.last ?? nil : nil
        return VStack(spacing: 3) {
            HStack(spacing: 10) {
                if let last = values.last ?? untimed {
                    Text(L("%@ кг", last.formatted(.number.precision(.fractionLength(1)))))
                        .font(.system(size: 17, weight: .semibold))
                } else { Text(L("Вес")).fontWeight(.semibold) }
                Spacer(minLength: 0)
                Button(intent: ChooseWeightPeriod(key: entry.key, period: entry.choosingPeriod ? entry.weightPeriod : nil)) {
                    HStack(spacing: 4) {
                        Text(entry.weightPeriod.title)
                        Image(systemName: entry.choosingPeriod ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(.secondary).frame(minHeight: 28).contentShape(Rectangle())
                }
                Link(destination: NutritionShortcut.weight.url) { WidgetPlusIcon(tall: entry.tall) }
                    .accessibilityLabel(L("Добавить вес"))
            }
            if entry.choosingPeriod {
                VStack(spacing: 4) {
                    periodRow(.day, .week)
                    periodRow(.month, .sixMonths)
                }
                .frame(maxHeight: 104)
                .frame(maxHeight: .infinity)
            } else if values.isEmpty {
                Text(untimed == nil ? L("Нет замеров за этот период") : L("Замер без времени"))
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                weightChart(series, low: values.min() ?? 0, high: values.max() ?? 0)
            }
        }
    }

    private func periodRow(_ first: HomeWeightPeriod, _ second: HomeWeightPeriod) -> some View {
        HStack(spacing: 5) {
            ForEach([first, second], id: \.self) { period in
                let selected = entry.weightPeriod == period
                Button(intent: ChooseWeightPeriod(key: entry.key, period: period)) {
                    Text(period.title)
                        .fontWeight(selected ? .semibold : .medium)
                        .foregroundStyle(selected ? Color.green : .primary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(selected ? Color.green.opacity(0.13) : Color.primary.opacity(0.06), in: Capsule())
                        .contentShape(Rectangle())
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func weightChart(_ series: [Double?], low: Double, high: Double) -> some View {
        let ticks = entry.weightPeriod.ticks
        return GeometryReader { geo in
            let inset = geo.size.width / Double(2 * ticks.count)
            let step = (geo.size.width - 2 * inset) / Double(max(1, series.count - 1))
            let points = series.indices.compactMap { i -> CGPoint? in
                guard let v = series[i] else { return nil }
                let ratio = high == low ? 0.5 : (high - v) / (high - low)
                return CGPoint(x: inset + Double(i) * step, y: 5 + ratio * max(0, geo.size.height - 28))
            }
            Path { path in path.addLines(points) }.stroke(.green, lineWidth: 2)
            ForEach(points.indices, id: \.self) { i in
                Circle().fill(.background).stroke(.green, lineWidth: 2).frame(width: 6, height: 6).position(points[i])
            }
            ForEach(ticks, id: \.self) { i in
                Text(weightTick(i)).font(.system(size: 11)).foregroundStyle(.secondary)
                    .position(x: inset + Double(i) * step, y: geo.size.height - 7)
            }
        }
    }

    private func weightTick(_ i: Int) -> String {
        let calendar = Calendar.current
        switch entry.weightPeriod {
        case .day: return String(format: "%02d:00", i)
        case .week: return WidgetFormat.weekday(i, ending: entry.date)
        case .month:
            let date = calendar.date(byAdding: .day, value: i - 29, to: entry.date) ?? entry.date
            return date.formatted(.dateTime.locale(Locale.current).day().month(.twoDigits))
        case .sixMonths:
            let date = calendar.date(byAdding: .month, value: i - 5, to: entry.date) ?? entry.date
            return date.formatted(.dateTime.locale(Locale.current).month(.abbreviated))
        }
    }
}

private extension HomeWeightPeriod {
    var title: String {
        switch self {
        case .day: L("За день")
        case .week: L("За неделю")
        case .month: L("За месяц")
        case .sixMonths: L("За 6 месяцев")
        }
    }

    var ticks: [Int] {
        switch self {
        case .day: [0, 6, 12, 18, 23]
        case .week: Array(0..<7)
        case .month: [0, 7, 14, 21, 29]
        case .sixMonths: Array(0..<6)
        }
    }
}
