import Charts
import SwiftUI

struct RoutineChartPoint: Identifiable {
    let date: Date
    let completed: Int
    let planned: Int

    var id: Date { date }
    var isFuture: Bool { date > Date.now }
    var fraction: Double { planned > 0 ? min(1, max(0, Double(completed) / Double(planned))) : 0 }
}

struct RoutineChart<Controls: View>: View {
    let points: [RoutineChartPoint]
    @ViewBuilder let controls: () -> Controls

    @State private var selectedDate: Date?
    @Environment(\.calendar) private var calendar

    private let locale = Locale(identifier: "ru_RU")

    private var selectedPoint: RoutineChartPoint? {
        guard let selectedDate else { return nil }
        return points.first { calendar.isDate($0.date, inSameDayAs: selectedDate) }
    }

    var body: some View {
        let completed = selectedPoint?.completed ?? points.reduce(0) { $0 + $1.completed }
        let planned = selectedPoint?.planned ?? points.reduce(0) { $0 + $1.planned }

        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    heading
                    Spacer(minLength: 0)
                    controls().fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 10) {
                    heading
                    controls()
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                if let selectedPoint {
                    Text(selectedPoint.date.formatted(.dateTime.day().month(.wide).locale(locale)))
                        .expFont(.caption, weight: .medium)
                        .foregroundStyle(.secondary)
                }
                Text(planned > 0 ? percentage(Double(completed) / Double(planned)) : "—")
                    .expFont(.title2, weight: .semibold)
                    .monospacedDigit()
                    .accessibilityIdentifier("routine.progress.value")
                Text(selectedPoint?.isFuture == true ? "Этот день ещё не наступил" :
                    planned > 0 ? "Выполнено \(completed) из \(planned)" : "Нет запланированных целей")
                    .expFont(.caption)
                    .foregroundStyle(.secondary)
            }
            if let first = points.first?.date, let last = points.last?.date,
               let end = calendar.dateInterval(of: .day, for: last)?.end {
                chart(domain: calendar.startOfDay(for: first)...end)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .expCard(padding: 16)
        .onChange(of: points.map(\.date)) { _, _ in selectedDate = nil }
    }

    private var heading: some View {
        Text("Выполнение")
            .expFont(.headline)
            .accessibilityAddTraits(.isHeader)
    }

    private func chart(domain: ClosedRange<Date>) -> some View {
        let pointWidth: MarkDimension = .ratio(points.count <= 7 ? 0.56 : 0.70)
        let ticks = points.enumerated().compactMap { index, point in
            points.count <= 7 || index.isMultiple(of: 7) ? center(of: point.date) : nil
        }

        return Chart {
            ForEach(points) { point in
                let position = PlottableValue.value("День", point.date, unit: .day, calendar: calendar)
                let label = point.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale))
                if point.planned > 0 {
                    RectangleMark(x: position, yStart: .value("Выполнение", 0.0),
                                  yEnd: .value("Выполнение", 1.0), width: pointWidth)
                        .cornerRadius(4)
                        .foregroundStyle(.secondary.opacity(0.12))
                        .accessibilityHidden(point.fraction > 0)
                        .accessibilityLabel(label)
                        .accessibilityValue("Выполнено 0 из \(point.planned)")
                    if point.fraction > 0 {
                        RectangleMark(x: position, yStart: .value("Выполнение", 0.0),
                                      yEnd: .value("Выполнение", point.fraction), width: pointWidth)
                            .cornerRadius(4)
                            .foregroundStyle(ExpCalcStyle.green)
                            .accessibilityLabel(label)
                            .accessibilityValue("Выполнено \(point.completed) из \(point.planned), \(percentage(point.fraction))")
                    }
                } else if !point.isFuture {
                    PointMark(x: position, y: .value("Выполнение", 0.015))
                        .symbol {
                            Capsule()
                                .fill(.secondary.opacity(0.4))
                                .frame(width: points.count <= 7 ? 8 : 4, height: 2)
                        }
                        .accessibilityLabel(label)
                        .accessibilityValue("Нет запланированных целей")
                }
            }
            if let selectedPoint {
                RuleMark(x: .value("Выбранный день", center(of: selectedPoint.date)))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(.primary.opacity(0.25))
                    .zIndex(-1)
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: 0.0...1.0)
        .chartXSelection(value: $selectedDate)
        .chartGesture { proxy in
            SpatialTapGesture().onEnded { tap in
                proxy.selectXValue(at: tap.location.x)
            }
        }
        .chartXAxis {
            AxisMarks(values: ticks) { axis in
                AxisValueLabel(collisionResolution: .greedy) {
                    if let date = axis.as(Date.self) {
                        Text(axisLabel(for: date))
                            .expFont(.caption2)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0.0, 0.5, 1.0]) { axis in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75))
                    .foregroundStyle(.secondary.opacity(0.22))
                AxisValueLabel {
                    if let fraction = axis.as(Double.self) {
                        Text(percentage(fraction)).expFont(.caption2)
                    }
                }
            }
        }
        .frame(height: 160)
        .accessibilityLabel("График выполнения по дням")
        .accessibilityIdentifier("routine.progress.chart")
    }

    private func center(of date: Date) -> Date {
        guard let day = calendar.dateInterval(of: .day, for: date) else { return date }
        return day.start.addingTimeInterval(day.duration / 2)
    }

    private func axisLabel(for date: Date) -> String {
        let format: Date.FormatStyle = points.count <= 7 ? .dateTime.weekday(.short) : .dateTime.day().month(.abbreviated)
        return date.formatted(format.locale(locale))
    }

    private func percentage(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }
}
