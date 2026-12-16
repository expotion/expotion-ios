import ExpotionDesign
import SwiftUI

struct DashboardView<Header: View>: View {
    let weights: any WeightReading & WeightWriting & WeightDeleting
    let diary: any DashboardEntryReading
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
    @State private var model = DashboardModel()
    @State private var showingHistory = false
    @State private var historyDay = Date.now
    @State private var chartDay = Date.now
    @State private var selectedRange: WeightRange = .month

    private var range: WeightRange {
        !isProMode && selectedRange == .day ? .month : selectedRange
    }

    var body: some View {
        let historyData = model.history(expert: isProMode) { deletionUndo.isHidden(.weight($0)) }
        return ScrollView {
            VStack(spacing: 8) {
                header()
                VStack(alignment: .leading, spacing: 20) {
                    weightHeader
                    chartCard(weights: historyData.visible)
                    stats(historyData)
                    history(historyData)
                }
                .frame(maxWidth: 960)
                .padding(18)
                .frame(maxWidth: .infinity)
            }
        }
        .recordSwipeContainer()
        .contentMargins(.bottom, bottomInset, for: .scrollContent)
        .background(weightCanvas.ignoresSafeArea())
        .task(id: "\(revision):\(isProMode)") { await model.load(weights: weights, diary: diary) }
        .refreshable { await model.load(weights: weights, diary: diary) }
        .alert(L("Не удалось обновить вес"), isPresented: Binding(
            get: { model.issue != nil }, set: { if !$0 { model.issue = nil } }
        )) {
            Button(L("ОК"), role: .cancel) { model.issue = nil }
        } message: { Text(model.issue ?? "") }
    }

    private var weightHeader: some View {
        HStack(spacing: 12) {
            ExpIconButton(title: L("Назад"), icon: "chevron.left", action: back)
                .accessibilityIdentifier("dashboard.back")
            Text(L("Вес"))
                .expFont(.headline, weight: .semibold)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            ExpIconButton(title: L("Добавить вес"), icon: "plus") { addWeight(range == .day ? chartDay : nil) }
                .accessibilityIdentifier("dashboard.addWeight")
        }
    }

    private func stats(_ history: WeightHistory) -> some View {
        let sorted = history.visible
        let delta = history.change
        let todayCalories = model.calories { deletionUndo.isHidden(.meal($0)) }
        let count = dynamicTypeSize.isAccessibilitySize ? 1 : horizontalSizeClass == .regular ? 4 : 2
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: count), spacing: 12) {
            WeightStat(label: L("Текущий вес"), value: sorted.last.map { weightValue($0.kg) } ?? "—")
            WeightStat(label: range == .day ? L("За всё время") : L("Изменение"), value: delta.map { weightValue($0, signed: true) } ?? "—",
                       color: delta.map { $0 < 0 ? .green : $0 > 0 ? .orange : .primary } ?? .primary)
            WeightStat(label: L("Записей"), value: model.loaded ? sorted.count.formatted() : "—")
            WeightStat(label: L("Калорий сегодня"), value: todayCalories.map { diaryNumber($0, digits: 0...0) } ?? "—")
        }
    }

    private func chartCard(weights sorted: [Weight]) -> some View {
        let snapshot = WeightSnapshot(weights: sorted, range: range, date: range == .day ? chartDay : .now)
        return VStack(alignment: .leading, spacing: 16) {
            rangePicker
            if range == .day {
                DatePicker(L("День"), selection: $chartDay, in: ...Date.now, displayedComponents: .date)
            }
            if !model.loaded {
                ProgressView().frame(maxWidth: .infinity, minHeight: 180)
            } else if sorted.isEmpty {
                ContentUnavailableView {
                    Label(L("Пока нет данных"), fixedSymbol: "scalemass", size: 48)
                } description: {
                    Text(L("Добавь первую запись, чтобы построить график."))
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
                    Text(range == .day ? L("Нет замеров с указанием времени") : L("Нет данных за выбранный период"))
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
                Text(L("Последний замер · ") + WeightRange.day.axisLabel(for: last.date))
                    .expFont(.footnote, weight: .semibold).foregroundStyle(.secondary)
                Text(weightValue(last.kg)).expFont(.largeTitle, weight: .semibold, design: .rounded)
                if let rate = snapshot.hourlyChange {
                    Text(L("%@ с %@ · %@ кг/ч", weightValue(last.kg - first.kg, signed: true), WeightRange.day.axisLabel(for: first.date), rate.formatted(.number.precision(.fractionLength(2)).sign(strategy: .always()))))
                        .expFont(.subheadline).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("weight.daySummary")
        }
    }

    private func chartSummary(average: Double, period: DateInterval) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("Средний вес"))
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
        Picker(L("Период"), selection: Binding(get: { range }, set: { selectedRange = $0 })) {
            ForEach(WeightRange.allCases.filter { isProMode || $0 != .day }) { value in
                Text(value.title).accessibilityLabel(value.accessibleTitle).tag(value)
            }
        }
    }

    private func history(_ history: WeightHistory) -> some View {
        let days = history.days
        let recent = history.recentDays
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L("История")).expFont(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(L("Вся история")) { historyDay = .now; showingHistory = true }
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
                                Text(L("Замеров: %lld", group.count) + (last.time.map { " · " + $0 } ?? ""))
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
            WeightArchive(weights: weights, day: $historyDay, history: history, delete: delete) { saved in
                model.apply(saved)
                onWeightChanged()
            }
        }
    }

    private func dayTitle(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return L("Сегодня") }
        if Calendar.current.isDateInYesterday(date) { return L("Вчера") }
        return date.formatted(.dateTime.day().month(.wide).locale(weightLocale))
    }

    private func delete(_ weight: Weight) {
        deletionUndo.schedule(.weight(weight.id), title: L("Запись веса удалена")) {
            try await weights.deleteWeight(id: weight.id)
            onWeightChanged()
        }
    }
}

extension DashboardView {
    init(api: APIClient, revision: Int, isProMode: Bool, back: @escaping () -> Void,
         addWeight: @escaping (Date?) -> Void, onWeightChanged: @escaping () -> Void,
         bottomInset: CGFloat, @ViewBuilder header: @escaping () -> Header) {
        self.init(weights: api.weightRepository, diary: api.diaryRepository,
                  revision: revision, isProMode: isProMode, back: back, addWeight: addWeight,
                  onWeightChanged: onWeightChanged, bottomInset: bottomInset, header: header)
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
