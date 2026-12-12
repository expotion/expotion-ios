import Charts
import SwiftUI
import UIKit

struct DashboardView<Header: View>: View {
    let api: APIClient
    let revision: Int
    let isProMode: Bool
    let back: () -> Void
    let addWeight: (Date?) -> Void
    let onWeightChanged: () -> Void
    let bottomInset: CGFloat
    @ViewBuilder let header: () -> Header
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(RecordDeletionUndo.self) private var deletionUndo
    @State private var weights: [Weight] = []
    @State private var showingHistory = false
    @State private var historyDay = Date.now
    @State private var chartDay = Date.now
    @State private var selectedRange: WeightRange = .month
    @State private var issue: String?
    @State private var loaded = false
    @State private var todayEntries: [Entry]?

    private var todayCalories: Double? {
        todayEntries?.filter { !deletionUndo.isHidden(.meal($0.id)) }
            .reduce(0) { $0 + ($1.product.diaryNutrient(\.caloriesPer100g, grams: $1.grams) ?? 0) }
    }

    private var range: WeightRange {
        !isProMode && selectedRange == .day ? .month : selectedRange
    }

    private var sorted: [Weight] {
        weights.filter { $0.kg.isFinite && !deletionUndo.isHidden(.weight($0.id)) }.sorted { ($0.date, $0.time ?? "") < ($1.date, $1.time ?? "") }
    }

    private func delta(for sorted: [Weight]) -> Double? {
        guard sorted.count > 1, let first = sorted.first, let last = sorted.last else { return nil }
        return last.kg - first.kg
    }

    var body: some View {
        let measurements = sorted
        let groups = Dictionary(grouping: measurements, by: \.date)
        // Match the server’s daily summary while retaining original timestamps for edits.
        let visibleWeights = isProMode ? measurements : groups
            .compactMap { _, day in day.first(where: { $0.time == nil }) ?? day.last }
            .sorted { $0.date < $1.date }
        return ScrollView {
            VStack(spacing: 8) {
                header()
                VStack(alignment: .leading, spacing: 20) {
                    weightHeader
                    chartCard(weights: visibleWeights)
                    stats(weights: visibleWeights)
                    history(days: groups)
                }
                .frame(maxWidth: 960)
                .padding(18)
                .frame(maxWidth: .infinity)
            }
        }
        .recordSwipeContainer()
        .contentMargins(.bottom, bottomInset, for: .scrollContent)
        .background(weightCanvas.ignoresSafeArea())
        .task(id: "\(revision):\(isProMode)") { await load() }
        .refreshable { await load() }
        .alert("Не удалось обновить вес", isPresented: Binding(
            get: { issue != nil }, set: { if !$0 { issue = nil } }
        )) {
            Button("ОК", role: .cancel) { issue = nil }
        } message: { Text(issue ?? "") }
    }

    private var weightHeader: some View {
        HStack(spacing: 12) {
            ExpIconButton(title: "Назад", icon: "chevron.left", action: back)
                .accessibilityIdentifier("dashboard.back")
            Text("Вес")
                .expFont(.headline, weight: .semibold)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            ExpIconButton(title: "Добавить вес", icon: "plus") { addWeight(range == .day ? chartDay : nil) }
                .accessibilityIdentifier("dashboard.addWeight")
        }
    }

    private func stats(weights sorted: [Weight]) -> some View {
        let delta = delta(for: sorted)
        let count = dynamicTypeSize.isAccessibilitySize ? 1 : horizontalSizeClass == .regular ? 4 : 2
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: count), spacing: 12) {
            WeightStat(label: "Текущий вес", value: sorted.last.map { weightValue($0.kg) } ?? "—")
            WeightStat(label: range == .day ? "За всё время" : "Изменение", value: delta.map { weightValue($0, signed: true) } ?? "—",
                       color: delta.map { $0 < 0 ? .green : $0 > 0 ? .orange : .primary } ?? .primary)
            WeightStat(label: "Записей", value: loaded ? sorted.count.formatted() : "—")
            WeightStat(label: "Калорий сегодня", value: todayCalories.map { diaryNumber($0, digits: 0...0) } ?? "—")
        }
    }

    private func chartCard(weights sorted: [Weight]) -> some View {
        let snapshot = WeightSnapshot(weights: sorted, range: range, date: range == .day ? chartDay : .now)
        return VStack(alignment: .leading, spacing: 16) {
            rangePicker
            if range == .day {
                DatePicker("День", selection: $chartDay, in: ...Date.now, displayedComponents: .date)
            }
            if !loaded {
                ProgressView().frame(maxWidth: .infinity, minHeight: 180)
            } else if sorted.isEmpty {
                ContentUnavailableView {
                    Label("Пока нет данных", fixedSymbol: "scalemass", size: 48)
                } description: {
                    Text("Добавь первую запись, чтобы построить график.")
                }
            } else {
                if let average = snapshot.average {
                    if range == .day {
                        daySummary(snapshot)
                    } else {
                        chartSummary(average: average, period: snapshot.period)
                    }
                    WeightGraph(snapshot: snapshot, range: range)
                } else {
                    Text(range == .day ? "Нет замеров с указанием времени" : "Нет данных за выбранный период")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 180)
                        .background(weightCanvas, in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
        .weightCard()
    }

    @ViewBuilder
    private func daySummary(_ snapshot: WeightSnapshot) -> some View {
        if let first = snapshot.points.first, let last = snapshot.points.last {
            VStack(alignment: .leading, spacing: 4) {
                Text("Последний замер · " + WeightRange.day.axisLabel(for: last.date))
                    .expFont(.footnote, weight: .semibold).foregroundStyle(.secondary)
                Text(weightValue(last.kg)).expFont(.largeTitle, weight: .semibold, design: .rounded)
                if let rate = snapshot.hourlyChange {
                    Text("\(weightValue(last.kg - first.kg, signed: true)) с \(WeightRange.day.axisLabel(for: first.date)) · \(rate.formatted(.number.precision(.fractionLength(2)).sign(strategy: .always()))) кг/ч")
                        .expFont(.subheadline).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("weight.daySummary")
        }
    }

    private func chartSummary(average: Double, period: DateInterval) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Средний вес")
                .expFont(.footnote, weight: .semibold)
                .foregroundStyle(.secondary)
            Text(weightValue(average))
                .expFont(.largeTitle, weight: .semibold, design: .rounded)
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(range.dateLabel(for: period))
                .expFont(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var rangePicker: some View {
        if dynamicTypeSize.isAccessibilitySize {
            periodPicker.pickerStyle(.menu)
        } else {
            periodPicker.pickerStyle(.segmented)
        }
    }

    private var periodPicker: some View {
        Picker("Период", selection: Binding(get: { range }, set: { selectedRange = $0 })) {
            ForEach(WeightRange.allCases.filter { isProMode || $0 != .day }) { value in
                Text(value.title).accessibilityLabel(value.accessibleTitle).tag(value)
            }
        }
    }

    private func history(days: [String: [Weight]]) -> some View {
        let recent = days.keys.sorted(by: >).prefix(3)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("История").expFont(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Вся история") { historyDay = .now; showingHistory = true }
                    .foregroundStyle(ExpCalcStyle.green)
                    .accessibilityIdentifier("weight.archive")
            }
            ForEach(recent, id: \.self) { key in
                if let date = DiaryDay.date(key), let group = days[key], let last = group.last {
                    if key != recent.first { Divider() }
                    let row = Button {
                        historyDay = date
                        showingHistory = true
                    } label: {
                        HStack(spacing: 10) {
                            VStack(spacing: 0) {
                                Text(date.formatted(.dateTime.weekday(.abbreviated).locale(weightLocale)).uppercased()).expFont(.caption2)
                                Text(date.formatted(.dateTime.day())).expFont(.headline)
                            }
                            .frame(width: 44, height: 46)
                            .foregroundStyle(Calendar.current.isDateInToday(date) ? ExpCalcStyle.green : Color.secondary)
                            .background(weightCanvas, in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(dayTitle(date)).expFont(.body, weight: .medium)
                                Text("Замеров: \(group.count)" + (last.time.map { " · " + $0 } ?? ""))
                                    .expFont(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            Text(weightValue(last.kg)).expFont(.body, weight: .semibold).monospacedDigit()
                            ExpSymbol("chevron.right", size: 13).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 3).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("weight.history.\(last.id)")
                    if group.count == 1 {
                        row.recordSwipeDelete(.weight(last.id), radius: 12) { delete(last) }
                    } else { row }
                }
            }
        }
        .weightCard()
        .sheet(isPresented: $showingHistory) {
            WeightArchive(api: api, day: $historyDay, groups: days, delete: delete) { saved in
                weights.removeAll { $0.id == saved.id || ($0.date == saved.date && $0.time == saved.time) }
                weights.append(saved)
                onWeightChanged()
            }
        }
    }

    private func dayTitle(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "Сегодня" }
        if Calendar.current.isDateInYesterday(date) { return "Вчера" }
        return date.formatted(.dateTime.day().month(.wide).locale(weightLocale))
    }

    private func delete(_ weight: Weight) {
        deletionUndo.schedule(.weight(weight.id), title: "Запись веса удалена") {
            try await api.deleteWeight(id: weight.id)
            onWeightChanged()
        }
    }

    private func load() async {
        async let daily = api.entries(date: DiaryDay.key(.now))
        do {
            let result = try await api.weights(timed: true)
            guard !Task.isCancelled else { return }
            weights = result
        } catch {
            if !Task.isCancelled { issue = error.localizedDescription }
        }
        if let entries = try? await daily, !Task.isCancelled {
            todayEntries = entries
        }
        if !Task.isCancelled { loaded = true }
    }
}

private struct WeightArchive: View {
    let api: APIClient
    @Binding var day: Date
    let groups: [String: [Weight]]
    let delete: (Weight) -> Void
    let saved: (Weight) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var todayRequest = 0
    @State private var editor: Editor?

    private enum Editor: Identifiable {
        case add
        case edit(Weight)
        var id: String {
            switch self {
            case .add: "add"
            case .edit(let weight): "edit-" + weight.id
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("История веса").expFont(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Сегодня") { day = .now; todayRequest += 1 }
                    .foregroundStyle(ExpCalcStyle.green)
                ExpIconButton(title: "Закрыть историю веса", icon: "xmark") { dismiss() }
                    .accessibilityIdentifier("weight.archive.close")
            }
            .padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 8)
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 4) {
                        NativeWeightCalendar(day: $day, latest: groups.compactMapValues { $0.last?.kg }, todayRequest: todayRequest)
                        Text("Под датой — последний вес за день, кг").expFont(.footnote).foregroundStyle(.secondary)
                    }
                    .weightCard(padding: 12)
                    details(groups[DiaryDay.key(day)] ?? [])
                }
                .frame(maxWidth: 480).padding(.horizontal, 16).padding(.bottom, 80)
            }
            .recordSwipeContainer()
        }
        .background(weightCanvas.ignoresSafeArea())
        .recordDeletionUndoBanner()
        .sheet(item: $editor) { route in
            let original: Weight? = if case .edit(let value) = route { value } else { nil }
            WeightEditorView(api: api, day: day, editing: original, didSave: { weight in
                day = DiaryDay.date(weight.date) ?? day
                saved(weight)
            }) { editor = nil }
        }
    }

    private func details(_ values: [Weight]) -> some View {
        VStack(spacing: 12) {
            HStack {
                Text(day.formatted(.dateTime.day().month(.wide).year().locale(weightLocale)))
                    .expFont(.headline)
                Spacer()
                Button { editor = .add } label: { Label("Добавить", systemImage: "plus") }
                    .foregroundStyle(ExpCalcStyle.green)
                    .accessibilityIdentifier("weight.archive.add")
            }
            if let first = values.first, let last = values.last {
                HStack {
                    metric("Средний вес", weightValue(values.reduce(0) { $0 + $1.kg } / Double(values.count)))
                    metric("За день", values.count > 1 ? weightValue(last.kg - first.kg, signed: true) : "—")
                }
                ForEach(values.reversed()) { weight in
                    Divider()
                    Button { editor = .edit(weight) } label: {
                        HStack {
                            Text(weight.time ?? "Без времени")
                            Spacer()
                            Text(weightValue(weight.kg)).expFont(.body, weight: .semibold)
                            ExpSymbol("pencil", size: 16).foregroundStyle(.secondary)
                        }
                        .monospacedDigit().frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("weight.measurement.\(weight.id)")
                    .recordSwipeDelete(.weight(weight.id), radius: 12) { delete(weight) }
                }
            } else {
                Text("Замеров нет").foregroundStyle(.secondary).padding(.vertical)
            }
        }
        .weightCard()
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).expFont(.footnote).foregroundStyle(.secondary)
            Text(value).expFont(.headline).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct NativeWeightCalendar: UIViewRepresentable {
    @Binding var day: Date
    let latest: [String: Double]
    let todayRequest: Int

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ru_RU")
        calendar.timeZone = .autoupdatingCurrent
        calendar.firstWeekday = 2
        return calendar
    }

    private static func components(_ date: Date) -> DateComponents {
        calendar.dateComponents([.year, .month, .day], from: date)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UICalendarView {
        let view = UICalendarView()
        view.calendar = Self.calendar
        view.locale = Locale(identifier: "ru_RU")
        view.tintColor = UIColor(ExpCalcStyle.green)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.availableDateRange = DateInterval(start: .distantPast, end: .now)
        view.delegate = context.coordinator
        let selection = UICalendarSelectionSingleDate(delegate: context.coordinator)
        view.selectionBehavior = selection
        let selected = Self.components(min(day, .now))
        view.visibleDateComponents = selected
        selection.selectedDate = selected
        return view
    }

    func updateUIView(_ view: UICalendarView, context: Context) {
        let old = context.coordinator.parent
        context.coordinator.parent = self
        let jump = old.todayRequest != todayRequest
        let selection = view.selectionBehavior as? UICalendarSelectionSingleDate
        let currentDate = selection?.selectedDate.flatMap { Self.calendar.date(from: $0) }
        if jump || currentDate.map({ !Self.calendar.isDate($0, inSameDayAs: day) }) != false {
            let selected = Self.components(jump ? .now : min(day, .now))
            view.setVisibleDateComponents(selected, animated: jump)
            selection?.setSelected(selected, animated: jump)
        }
        if old.latest != latest {
            let changed = Set(old.latest.keys).union(latest.keys).filter { old.latest[$0] != latest[$0] }
            view.reloadDecorations(forDateComponents: changed.compactMap(DiaryDay.date).map(Self.components), animated: true)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UICalendarView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        return uiView.systemLayoutSizeFitting(
            CGSize(width: width, height: 0),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
    }

    final class Coordinator: NSObject, UICalendarViewDelegate, UICalendarSelectionSingleDateDelegate {
        var parent: NativeWeightCalendar
        init(_ parent: NativeWeightCalendar) { self.parent = parent }

        func dateSelection(_ selection: UICalendarSelectionSingleDate, didSelectDate components: DateComponents?) {
            guard let components, let date = NativeWeightCalendar.calendar.date(from: components) else { return }
            parent.day = date
        }

        func calendarView(_ view: UICalendarView, decorationFor components: DateComponents) -> UICalendarView.Decoration? {
            guard let date = view.calendar.date(from: components),
                  let kg = parent.latest[DiaryDay.key(date)] else { return nil }
            let value = kg.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "ru_RU")))
            return .customView {
                let label = UILabel()
                label.text = value
                label.textColor = .secondaryLabel
                label.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
                label.textAlignment = .center
                label.adjustsFontSizeToFitWidth = true
                label.minimumScaleFactor = 0.75
                label.accessibilityLabel = value + " кг"
                return label
            }
        }
    }
}

private struct WeightStat: View {
    let label: String
    let value: String
    var color: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).expFont(.caption, weight: .semibold).foregroundStyle(.secondary)
            Text(value).expFont(.title2, weight: .semibold).monospacedDigit().foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .weightCard(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

enum WeightRange: CaseIterable, Identifiable {
    case day, week, month, sixMonths, year

    var id: Self { self }
    var title: String {
        switch self {
        case .day: "Д"
        case .week: "Н"
        case .month: "М"
        case .sixMonths: "6М"
        case .year: "Г"
        }
    }

    var accessibleTitle: String {
        switch self {
        case .day: "День"
        case .week: "Неделя"
        case .month: "Месяц"
        case .sixMonths: "Шесть месяцев"
        case .year: "Год"
        }
    }

    var bucket: Calendar.Component {
        switch self {
        case .day, .week, .month: .day
        case .sixMonths: .weekOfYear
        case .year: .month
        }
    }

    func period(endingOn date: Date, calendar: Calendar) -> DateInterval {
        let today = calendar.startOfDay(for: date)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? date
        let start: Date?
        switch self {
        case .day: start = today
        case .week: start = calendar.date(byAdding: .day, value: -7, to: tomorrow)
        case .month: start = calendar.date(byAdding: .month, value: -1, to: tomorrow)
        case .sixMonths: start = calendar.date(byAdding: .month, value: -6, to: tomorrow)
        case .year: start = calendar.date(byAdding: .year, value: -1, to: tomorrow)
        }
        return DateInterval(start: start ?? today, end: tomorrow)
    }

    func dateLabel(for period: DateInterval) -> String {
        let format = Date.FormatStyle.dateTime.day().month(.abbreviated).year().locale(weightLocale)
        if self == .day { return period.start.formatted(format) }
        let inclusiveEnd = period.end.addingTimeInterval(-1)
        return "\(period.start.formatted(format)) – \(inclusiveEnd.formatted(format))"
    }

    func axisLabel(for date: Date) -> String {
        let format: Date.FormatStyle
        switch self {
        case .day: format = .dateTime.hour().minute()
        case .month: format = .dateTime.day().month(.abbreviated)
        case .week: format = .dateTime.weekday(.short)
        case .sixMonths, .year: format = .dateTime.month(.abbreviated)
        }
        return date.formatted(format.locale(weightLocale))
    }

    func ticks(in period: DateInterval, calendar: Calendar) -> [Date] {
        let component: Calendar.Component
        let stride: Int
        switch self {
        case .day: (component, stride) = (.hour, 6)
        case .week: (component, stride) = (.day, 1)
        case .month: (component, stride) = (.day, 7)
        case .sixMonths: (component, stride) = (.month, 1)
        case .year: (component, stride) = (.month, 3)
        }
        let anchor = component == .month
            ? calendar.dateInterval(of: .month, for: period.start)?.start ?? period.start
            : period.start
        var result: [Date] = []
        var tick = anchor
        while tick < period.end {
            if tick >= period.start { result.append(tick) }
            guard let next = calendar.date(byAdding: component, value: stride, to: tick), next > tick else { break }
            tick = next
        }
        return result
    }
}

struct WeightPoint: Identifiable {
    let date: Date
    let kg: Double
    let period: DateInterval
    var id: Date { date }
}

struct WeightSnapshot {
    let period: DateInterval
    let points: [WeightPoint]
    let average: Double?
    let ticks: [Date]

    var hourlyChange: Double? {
        guard let first = points.first, let last = points.last, last.date > first.date else { return nil }
        return (last.kg - first.kg) * 3600 / last.date.timeIntervalSince(first.date)
    }

    init(weights: [Weight], range: WeightRange, date: Date = .now) {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        let period = range.period(endingOn: date, calendar: calendar)
        self.period = period
        ticks = range.ticks(in: period, calendar: calendar)
        if range == .day {
            let key = DiaryDay.key(date)
            // A date-only entry has no known time. Never plot it as a midday measurement.
            let measurements = weights.compactMap { weight -> WeightPoint? in
                guard weight.date == key, weight.kg.isFinite, let time = weight.time else { return nil }
                let parts = time.split(separator: ":")
                guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
                      (0...23).contains(hour), (0...59).contains(minute),
                      let instant = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: period.start),
                      instant < period.end else { return nil }
                return WeightPoint(date: instant, kg: weight.kg, period: period)
            }.sorted { $0.date < $1.date }
            points = measurements
            average = measurements.isEmpty ? nil : measurements.reduce(0) { $0 + $1.kg } / Double(measurements.count)
            return
        }
        var buckets: [DateInterval: [Double]] = [:]
        var sum = 0.0
        var count = 0
        for weight in weights {
            guard weight.kg.isFinite, let date = DiaryDay.date(weight.date), date >= period.start, date < period.end,
                  let bucket = calendar.dateInterval(of: range.bucket, for: date) else { continue }
            buckets[bucket, default: []].append(weight.kg)
            sum += weight.kg
            count += 1
        }
        average = count == 0 ? nil : sum / Double(count)
        points = buckets.map { bucket, values in
            let start = max(bucket.start, period.start)
            let end = min(bucket.end, period.end)
            let center = start.addingTimeInterval(end.timeIntervalSince(start) / 2)
            return WeightPoint(date: center, kg: values.reduce(0, +) / Double(values.count),
                               period: DateInterval(start: start, end: end))
        }.sorted { $0.date < $1.date }
    }
}

private struct WeightGraph: View {
    let snapshot: WeightSnapshot
    let range: WeightRange

    private func pointLabel(_ point: WeightPoint) -> String {
        if range == .day { return range.axisLabel(for: point.date) }
        if range.bucket == .day {
            return point.date.formatted(.dateTime.day().month(.wide).locale(weightLocale))
        }
        return range.dateLabel(for: point.period)
    }

    var body: some View {
        let minimum = floor((snapshot.points.map(\.kg).min() ?? 0) - 0.5)
        let maximum = ceil((snapshot.points.map(\.kg).max() ?? 1) + 0.5)
        let green = Color(red: 0.09, green: 0.63, blue: 0.28)
        Chart {
            ForEach(snapshot.points) { point in
                let date = pointLabel(point)
                LineMark(x: .value("Дата", point.date), y: .value("Вес", point.kg))
                    .foregroundStyle(green)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .accessibilityHidden(true)
                PointMark(x: .value("Дата", point.date), y: .value("Вес", point.kg))
                    .symbol {
                        Circle()
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                            .overlay { Circle().strokeBorder(green, lineWidth: 2) }
                            .frame(width: 9, height: 9)
                    }
                    .accessibilityLabel(date)
                    .accessibilityValue(weightValue(point.kg))
            }
        }
        .chartXScale(domain: snapshot.period.start...snapshot.period.end)
        .chartYScale(domain: minimum...maximum)
        .chartXAxis {
            AxisMarks(values: snapshot.ticks) { axis in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75, dash: [3, 4]))
                    .foregroundStyle(.secondary.opacity(0.35))
                AxisValueLabel(collisionResolution: .greedy) {
                    if let date = axis.as(Date.self) {
                        Text(range.axisLabel(for: date)).expFont(.caption2)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { axis in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75)).foregroundStyle(.secondary.opacity(0.25))
                AxisValueLabel {
                    if let value = axis.as(Double.self) {
                        Text(value.formatted(.number.precision(.fractionLength(1)))).expFont(.caption2)
                    }
                }
            }
        }
        .frame(height: 210)
        .accessibilityLabel("График веса")
    }
}

private func weightValue(_ weight: Double, signed: Bool = false) -> String {
    let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
    return weight.formatted(signed ? format.sign(strategy: .always()) : format) + " кг"
}

private let weightCanvas = Color(uiColor: .systemGroupedBackground)
private let weightLocale = Locale(identifier: "ru_RU")

private extension View {
    func weightCard(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
}

struct WeightEditorView: View {
    @AppStorage("expcalc.proMode") private var isProMode = false
    @State private var time = Date.now
    let api: APIClient
    let onSaved: () -> Void
    @State private var date: Date
    @State private var draftByDate: [String: String] = [:]
    @State private var existing: [Weight] = []
    @State private var showsCalendar = false
    @State private var saving = false
    @State private var issue: String?
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    private let editing: Weight?
    private let didSave: ((Weight) -> Void)?

    init(api: APIClient, day: Date, editing: Weight? = nil, didSave: ((Weight) -> Void)? = nil, onSaved: @escaping () -> Void) {
        self.api = api
        self.onSaved = onSaved
        self.editing = editing
        self.didSave = didSave
        _date = State(initialValue: min(day, .now))
    }

    private var measurementTime: String? {
        if let editing { return editing.time }
        guard isProMode else { return nil }
        let components = Calendar.current.dateComponents([.hour, .minute], from: time)
        return String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
    }

    private var recordForDate: Weight? {
        let key = DiaryDay.key(date)
        if let editing { return editing }
        let selectedTime = measurementTime
        return existing.first { $0.date == key && $0.time == selectedTime }
    }

    private var kilograms: String {
        draftByDate[DiaryDay.key(date)] ?? recordForDate.map { $0.kg.formatted(.number.grouping(.never)) } ?? ""
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top) {
                        EditorHeading(title: recordForDate == nil ? "Добавить вес" : "Обновить вес", subtitle: "Запись веса")
                        Spacer()
                        ExpIconButton(title: "Закрыть", icon: "xmark", color: .primary) { dismiss() }
                            .disabled(saving)
                    }
                    EditorNumberField(label: "Вес", unit: "кг") {
                        TextField("0", text: Binding(
                            get: { kilograms },
                            set: { draftByDate[DiaryDay.key(date)] = $0 }
                        ))
                            .keyboardType(.decimalPad)
                            .focused($focused)
                            .disabled(saving)
                            .accessibilityLabel("Вес в килограммах")
                            .accessibilityIdentifier("weight.kg")
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Дата").expFont(.subheadline, weight: .medium).foregroundStyle(.secondary)
                        Button {
                            focused = false
                            showsCalendar = true
                        } label: {
                            HStack(spacing: 10) {
                                ExpSymbol("calendar").foregroundStyle(ExpCalcStyle.green)
                                Text(date.formatted(.dateTime.day().month(.wide).year().locale(weightLocale)))
                                    .foregroundStyle(.primary)
                                Spacer()
                                ExpSymbol("chevron.down", size: 12, weight: .semibold)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .expInputSurface()
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(saving || editing != nil)
                        .accessibilityIdentifier("weight.openCalendar")
                    }
                    if let editing {
                        if let time = editing.time { LabeledContent("Время замера", value: time) }
                    } else if isProMode {
                        DatePicker("Время замера", selection: $time, displayedComponents: .hourAndMinute)
                            .accessibilityIdentifier("weight.time")
                            .disabled(saving)
                    }
                    if let issue { Text(issue).foregroundStyle(.red) }
                    ExpPrimaryButton(
                        title: saving ? "Сохраняю…" : recordForDate == nil ? "Сохранить" : "Обновить запись",
                        action: save
                    )
                        .disabled(saving || (DiaryDay.number(kilograms) ?? 0) <= 0)
                }
                .weightEditorLayout()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(weightCanvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .submitLabel(.return)
            .onSubmit(save)
        }
        .sheet(isPresented: $showsCalendar) {
            DiaryCalendarSheet(day: $date) { showsCalendar = false }
        }
        .task {
            focused = true
            if editing == nil, let values = try? await api.weights(timed: isProMode), !Task.isCancelled {
                existing = values
            }
        }
        .interactiveDismissDisabled(saving)
    }

    private func save() {
        guard !saving, let value = DiaryDay.number(kilograms), value > 0 else { return }
        let key = DiaryDay.key(date)
        let timestamp = measurementTime
        saving = true
        issue = nil
        Task {
            defer { saving = false }
            do {
                let saved = try await api.saveWeight(kg: value, date: editing?.date ?? key, time: timestamp)
                didSave?(saved)
                onSaved()
            } catch APIError.failed(status: 405, message: _) where timestamp != nil {
                issue = "Сервер пока не поддерживает замеры с указанием времени. Запись не сохранена."
            } catch { issue = error.localizedDescription }
        }
    }
}

struct GoalsEditorView: View {
    let api: APIClient
    let onSaved: (Goals) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var calories: String
    @State private var protein: String
    @State private var fat: String
    @State private var carbs: String
    @State private var mode: NutritionGoalMode
    @State private var showsModeOptions = false
    @State private var saving = false
    @State private var issue: String?
    @FocusState private var focusedField: GoalField?

    private enum GoalField: Hashable { case calories, protein, fat, carbs }

    init(api: APIClient, goals: Goals, onSaved: @escaping (Goals) -> Void) {
        self.api = api
        self.onSaved = onSaved
        _calories = State(initialValue: goals.cal.formatted(.number.grouping(.never).precision(.fractionLength(0))))
        _protein = State(initialValue: String(goals.prot))
        _fat = State(initialValue: String(goals.fat))
        _carbs = State(initialValue: String(goals.carb))
        _mode = State(initialValue: goals.goalMode)
    }

    private var draft: Goals? {
        guard let cal = Int(calories), cal > 0,
              let prot = DiaryDay.number(protein), prot >= 0,
              let fat = DiaryDay.number(fat), fat >= 0,
              let carb = DiaryDay.number(carbs), carb >= 0 else { return nil }
        return Goals(cal: Double(cal), prot: prot, fat: fat, carb: carb, mode: mode)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    EditorHeading(title: "Цели", subtitle: "Новые нормы КБЖУ и режим применяются сразу к сегодняшнему дню.")
                    field("Калории", unit: "ккал", value: $calories, focus: .calories, identifier: "goals.calories")
                    field("Белки", value: $protein, focus: .protein)
                    field("Жиры", value: $fat, focus: .fat)
                    field("Углеводы", value: $carbs, focus: .carbs)
                    modePicker
                    if focusedField == nil {
                        ExpPrimaryButton(title: "Сохранить", action: save)
                            .disabled(!canSave)
                    }
                }
                .overlayPreferenceValue(GoalModeAnchor.self) { anchor in
                    if showsModeOptions, let anchor {
                        GeometryReader { geometry in
                            let row = geometry[anchor]
                            let width = min(250, row.width - 14)
                            ZStack(alignment: .topLeading) {
                                Color.clear.contentShape(Rectangle())
                                    .onTapGesture { showsModeOptions = false }
                                modeOptions
                                    .frame(width: width)
                                    .frame(height: max(0, row.maxY - 8), alignment: .bottom)
                                    .offset(x: row.maxX - width - 14)
                            }
                        }
                    }
                }
                .weightEditorLayout()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(weightCanvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть", systemImage: "xmark") { dismiss() }
                        .tint(.primary)
                        .disabled(saving)
                }
                if focusedField != nil {
                    ToolbarItem(placement: .confirmationAction) { compactSaveButton }
                }
            }
            .submitLabel(.return)
            .onSubmit(save)
        }
        .interactiveDismissDisabled(saving)
        .alert("Не удалось сохранить цель", isPresented: Binding(
            get: { issue != nil },
            set: { if !$0 { issue = nil } }
        )) {
            Button("Закрыть", role: .cancel) {}
        } message: {
            Text(issue ?? "")
        }
    }

    private var canSave: Bool { !saving && draft != nil }

    private var compactSaveButton: some View {
        Button(action: save) {
            Text("Сохранить")
                .expFont(.headline, weight: .semibold)
                .foregroundStyle(canSave ? Color.primary : Color.secondary)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(ExpCalcStyle.surface, in: Capsule())
                .overlay { Capsule().strokeBorder(Color.primary.opacity(0.12)) }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!canSave)
    }

    private var modePicker: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button {
                focusedField = nil
                showsModeOptions.toggle()
            } label: {
                HStack {
                    Text("Режим").expFont(.body, weight: .medium)
                    Spacer(minLength: 8)
                    Text(modeTitle(mode)).expFont(.body)
                    ExpSymbol(showsModeOptions ? "chevron.up" : "chevron.down", size: 12, weight: .semibold)
                }
                .expInputSurface()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Режим цели")
            .accessibilityValue(modeTitle(mode))
            .accessibilityIdentifier("goals.mode")

            .anchorPreference(key: GoalModeAnchor.self, value: .bounds) { $0 }

            Text(mode == .gain
                 ? "Сверх нормы появится более толстая линия того же цвета."
                 : "Превышение нормы КБЖУ отмечается красным.")
                .expFont(.footnote)
                .foregroundStyle(.secondary)
        }
        .disabled(saving)
    }

    private var modeOptions: some View {
        VStack(spacing: 0) {
            modeOption(.lose)
            modeOption(.maintain)
            modeOption(.gain)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(ExpCalcStyle.surface, in: .rect(cornerRadius: 32))
        .overlay {
            RoundedRectangle(cornerRadius: 32)
                .strokeBorder(Color.primary.opacity(0.12))
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .accessibilityAction(.escape) { showsModeOptions = false }
    }

    private func modeOption(_ option: NutritionGoalMode) -> some View {
        Button {
            mode = option
            showsModeOptions = false
        } label: {
            HStack {
                ExpSymbol("checkmark")
                    .opacity(mode == option ? 1 : 0)
                    .frame(width: 20)
                    .accessibilityHidden(true)
                Text(modeTitle(option))
                Spacer(minLength: 0)
            }
            .expFont(.body)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mode == option ? .isSelected : [])
    }

    private func modeTitle(_ mode: NutritionGoalMode) -> String {
        switch mode {
        case .lose: "Похудение"
        case .maintain: "Поддержание"
        case .gain: "Набор"
        }
    }

    private func field(_ name: String, unit: String = "г", value: Binding<String>, focus: GoalField, identifier: String? = nil) -> some View {
        EditorNumberField(label: name, unit: unit) {
            TextField("0", text: value)
                .keyboardType(.numbersAndPunctuation)
                .focused($focusedField, equals: focus)
                .accessibilityLabel("\(name), \(unit)")
                .accessibilityIdentifier(identifier ?? name)
        }
    }

    private func save() {
        guard let draft, !saving else { return }
        saving = true
        issue = nil
        Task {
            defer { saving = false }
            do { onSaved(try await api.saveGoals(draft)) }
            catch { issue = error.localizedDescription }
        }
    }
}

private struct GoalModeAnchor: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

private struct EditorHeading: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).expFont(.title2, weight: .semibold).accessibilityAddTraits(.isHeader)
            Text(subtitle).expFont(.subheadline).foregroundStyle(.secondary)
        }
    }
}

private struct EditorNumberField<Field: View>: View {
    let label: String
    let unit: String
    @ViewBuilder let field: () -> Field

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).expFont(.subheadline, weight: .medium).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            HStack {
                field().expFont(.body, weight: .semibold).monospacedDigit()
                Text(unit).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .expInputSurface()
        }
    }
}

private extension View {
    func weightEditorLayout() -> some View {
        self.frame(maxWidth: 480)
            .padding(20)
            .frame(maxWidth: .infinity)
    }
}
