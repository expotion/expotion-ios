import ExpotionDesign
import Charts
import SwiftUI

enum RoutinePeriod: CaseIterable, Identifiable {
    case week, month, sixMonths, year

    var id: Self { self }

    var title: String {
        switch self {
        case .week: L("Неделя")
        case .month: L("Мес")
        case .sixMonths: L("6М")
        case .year: L("Год")
        }
    }

    var accessibleTitle: String {
        switch self {
        case .week: L("Неделя")
        case .month: L("Месяц")
        case .sixMonths: L("Шесть месяцев")
        case .year: L("Год")
        }
    }

    fileprivate var unit: Calendar.Component {
        switch self {
        case .week, .month: .day
        case .sixMonths: .weekOfYear
        case .year: .month
        }
    }

    fileprivate func interval(anchoredAt date: Date, calendar: Calendar) -> DateInterval {
        if self == .week, let week = calendar.dateInterval(of: .weekOfYear, for: date) { return week }
        let day = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        let start: Date?
        switch self {
        case .week: start = calendar.date(byAdding: .day, value: -7, to: end)
        case .month: start = calendar.date(byAdding: .month, value: -1, to: end)
        case .sixMonths: start = calendar.date(byAdding: .month, value: -6, to: end)
        case .year: start = calendar.date(byAdding: .year, value: -1, to: end)
        }
        return DateInterval(start: start ?? day, end: end)
    }
}

struct RoutineChartPoint: Identifiable {
    let date: Date
    let completed: Int
    let planned: Int

    var id: Date { date }
    var fraction: Double { planned > 0 ? min(1, max(0, Double(completed) / Double(planned))) : 0 }
}

struct RoutineChart<Controls: View>: View {
    let points: [RoutineChartPoint]
    let period: RoutinePeriod
    let anchor: Date
    @ViewBuilder let controls: () -> Controls

    @State private var selectedDate: Date?
    @State private var scrollPosition: Date
    @Environment(\.dynamicTypeSize) private var typeSize

    private let locale = Locale.current
    private let calendar: Calendar

    init(points: [RoutineChartPoint], period: RoutinePeriod, anchor: Date, @ViewBuilder controls: @escaping () -> Controls) {
        self.points = points
        self.period = period
        self.anchor = anchor
        self.controls = controls
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .autoupdatingCurrent
        self.calendar = calendar
        _scrollPosition = State(initialValue: period.interval(anchoredAt: anchor, calendar: calendar).start)
    }

    private var initialWindow: DateInterval { period.interval(anchoredAt: anchor, calendar: calendar) }

    private var buckets: [RoutineChartPoint] {
        guard period.unit != .day else { return points }
        let groups = Dictionary(grouping: points) {
            calendar.dateInterval(of: period.unit, for: $0.date)?.start ?? $0.date
        }
        return groups.map { start, items in
            RoutineChartPoint(date: start, completed: items.reduce(0) { $0 + $1.completed },
                              planned: items.reduce(0) { $0 + $1.planned })
        }.sorted { $0.date < $1.date }
    }

    var body: some View {
        let window = initialWindow
        let buckets = buckets
        let selected = selectedDate.flatMap { date in
            buckets.first { calendar.isDate($0.date, equalTo: date, toGranularity: period.unit) }
        }
        let domain = chartDomain(buckets, window: window)
        let start = min(max(scrollPosition, domain.lowerBound), domain.upperBound - window.duration)
        let end = start + window.duration
        let visibleStart = calendar.startOfDay(for: start)
        let visible = points.filter { $0.date >= visibleStart && $0.date < end }
        // Keep the full scroll domain, but materialize only nearby chart marks.
        let rendered = visibleStart - window.duration ... visibleStart + 2 * window.duration + 86_400
        let nearby = buckets.filter { rendered.contains($0.date) }
        let completed = selected?.completed ?? visible.reduce(0) { $0 + $1.completed }
        let planned = selected?.planned ?? visible.reduce(0) { $0 + $1.planned }

        VStack(alignment: .leading, spacing: 12) {
            Text(L("Выполнение")).expFont(.headline).accessibilityAddTraits(.isHeader)
            controls()
            VStack(alignment: .leading, spacing: 4) {
                Text(selected.map { bucketLabel($0.date) } ?? visiblePeriodLabel(start: start, end: end))
                    .expFont(.caption, weight: .medium)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("routine.progress.period")
                Text(planned > 0 ? percentage(Double(completed) / Double(planned)) : "—")
                    .expFont(.title2, weight: .semibold)
                    .monospacedDigit()
                    .accessibilityIdentifier("routine.progress.value")
                Text(planned > 0 ? L("Выполнено %lld из %lld", completed, planned) : L("Нет запланированных целей"))
                    .expFont(.caption)
                    .foregroundStyle(.secondary)
            }
            chart(nearby, domain: domain, rendered: rendered, visibleDuration: window.duration, selected: selected)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .expCard(padding: 16)
        .onChange(of: anchor) { _, _ in
            selectedDate = nil
            scrollPosition = initialWindow.start
        }
        .onChange(of: scrollPosition) { before, after in
            if !calendar.isDate(before, inSameDayAs: after) { selectedDate = nil }
        }
    }

    private func visiblePeriodLabel(start: Date, end: Date) -> String {
        let formatter = DateIntervalFormatter()
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone
        formatter.dateTemplate = "d MMM yyyy"
        return formatter.string(from: start, to: max(start, end - 1))
    }

    private func chartDomain(_ buckets: [RoutineChartPoint], window: DateInterval) -> ClosedRange<Date> {
        let start = min(window.start, buckets.first?.date ?? window.start)
        let finalBucketEnd = buckets.last.flatMap { calendar.dateInterval(of: period.unit, for: $0.date)?.end }
        let end = max(window.end, finalBucketEnd ?? window.end)
        return start...end
    }

    private func chart(
        _ buckets: [RoutineChartPoint],
        domain: ClosedRange<Date>,
        rendered: ClosedRange<Date>,
        visibleDuration: TimeInterval,
        selected: RoutineChartPoint?
    ) -> some View {
        let width: CGFloat = switch period {
        case .week: 18
        case .month, .sixMonths: 6
        case .year: 12
        }
        // Large percentage labels leave less plot width, especially for 31 daily bars.
        let barWidth: MarkDimension = typeSize.isAccessibilitySize ? .ratio(0.7) : .fixed(width)

        let axisDates = axisDates(in: rendered, domain: domain)
        let axisFormat: Date.FormatStyle = switch period {
        case .week: .dateTime.weekday(.short)
        case .month: .dateTime.day().month(.abbreviated)
        case .sixMonths, .year: .dateTime.month(.abbreviated)
        }

        return Chart {
            ForEach(buckets) { point in
                let position = PlottableValue.value(L("Период"), point.date, unit: period.unit, calendar: calendar)
                let label = bucketLabel(point.date)
                if point.planned > 0 {
                    RectangleMark(x: position, yStart: .value(L("Выполнение"), 0.0),
                                  yEnd: .value(L("Выполнение"), 1.0), width: barWidth)
                        .cornerRadius(4)
                        .foregroundStyle(.secondary.opacity(0.12))
                        .accessibilityHidden(point.fraction > 0)
                        .accessibilityLabel(label)
                        .accessibilityValue(L("Выполнено %lld из %lld", 0, point.planned))
                    if point.fraction > 0 {
                        RectangleMark(x: position, yStart: .value(L("Выполнение"), 0.0),
                                      yEnd: .value(L("Выполнение"), point.fraction), width: barWidth)
                            .cornerRadius(4)
                            .foregroundStyle(ExpCalcStyle.green)
                            .accessibilityLabel(label)
                            .accessibilityValue(L("Выполнено %lld из %lld, %@", point.completed, point.planned, percentage(point.fraction)))
                    }
                } else {
                    PointMark(x: position, y: .value(L("Выполнение"), 0.015))
                        .symbol {
                            Capsule().fill(.secondary.opacity(0.4))
                                .frame(width: typeSize.isAccessibilitySize ? 3 : min(8, width), height: 2)
                        }
                        .accessibilityLabel(label)
                        .accessibilityValue(L("Нет запланированных целей"))
                }
            }
            if let selected, let bucket = calendar.dateInterval(of: period.unit, for: selected.date) {
                RuleMark(x: .value(L("Выбранный период"), bucket.start + bucket.duration / 2))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(.primary.opacity(0.25))
                    .zIndex(-1)
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: 0.0...1.0)
        .chartScrollableAxes(.horizontal)
        .chartXVisibleDomain(length: visibleDuration)
        .chartScrollPosition(x: $scrollPosition)
        .chartXSelection(value: $selectedDate)
        .chartGesture { proxy in
            SpatialTapGesture().onEnded { proxy.selectXValue(at: $0.location.x) }
        }
        .chartXAxis {
            AxisMarks(values: axisDates) { axis in dateAxis(axis, format: axisFormat) }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0.0, 0.5, 1.0]) { axis in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75))
                    .foregroundStyle(.secondary.opacity(0.22))
                AxisValueLabel {
                    if let fraction = axis.as(Double.self) { Text(percentage(fraction)).expFont(.caption2) }
                }
            }
        }
        .frame(height: typeSize.isAccessibilitySize ? max(210, ExpTextStyle.caption2.size(at: typeSize) * 8) : 160)
        .accessibilityLabel(L("График выполнения"))
        .accessibilityIdentifier("routine.progress.chart")
    }

    private func axisDates(in rendered: ClosedRange<Date>, domain: ClosedRange<Date>) -> [Date] {
        let start = max(rendered.lowerBound, domain.lowerBound)
        let end = min(rendered.upperBound, domain.upperBound)
        let unit: Calendar.Component = switch period {
        case .week: .day
        case .month: .weekOfYear
        case .sixMonths: .month
        case .year: .quarter
        }
        var date = calendar.dateInterval(of: unit, for: start)?.start ?? start
        var dates: [Date] = []
        while date <= end {
            if date >= domain.lowerBound { dates.append(date) }
            guard let next = calendar.date(byAdding: unit, value: 1, to: date), next > date else { break }
            date = next
        }
        return dates
    }

    private func dateAxis(_ axis: AxisValue, format: Date.FormatStyle) -> some AxisMark {
        AxisValueLabel(collisionResolution: .greedy) {
            if let date = axis.as(Date.self) {
                Text(date.formatted(format.locale(locale))).expFont(.caption2).fixedSize()
            }
        }
    }

    private func bucketLabel(_ date: Date) -> String {
        if period == .year { return date.formatted(.dateTime.month(.wide).year().locale(locale)) }
        let format = Date.FormatStyle.dateTime.day().month(.wide).locale(locale)
        if period == .sixMonths, let week = calendar.dateInterval(of: .weekOfYear, for: date) {
            return "\(week.start.formatted(format)) – \((week.end - 1).formatted(format))"
        }
        return date.formatted(format)
    }

    private func percentage(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }
}
