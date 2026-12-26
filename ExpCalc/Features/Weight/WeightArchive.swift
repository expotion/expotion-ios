import ExpotionDesign
import SwiftUI

struct WeightArchive: View {
    let weights: any WeightReading & WeightWriting
    @Binding var day: Date
    let history: WeightHistory
    let delete: (Weight) -> Void
    let saved: (Weight) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.expUsesLargeLayout) private var large
    @Environment(\.expWindowWidth) private var windowWidth
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var editor: Editor?

    // Even at the default font there isn't space for seven columns of values at 320 pt.
    private var useList: Bool { large || windowWidth <= 350 || voiceOver }
    private var dayKey: String { DiaryDay.key(day) }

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
                if !large { heading }
                Spacer()
                ExpIconButton(title: L("Закрыть историю веса"), icon: "xmark") { dismiss() }
                    .accessibilityIdentifier("weight.archive.close")
            }
            .padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if large { heading }
                    if useList {
                        MeasurementDatePicker(L("Дата"), selection: $day, in: ...Date.now, displayedComponents: .date)
                            .accessibilityIdentifier("weight.archive.date")
                    } else {
                        VStack(spacing: 4) {
                            NativeWeightCalendar(day: $day, latest: history.latestByDate)
                            Text(L("Под датой — последний вес за день, кг")).expFont(.footnote).foregroundStyle(.secondary)
                        }
                        .weightCard(padding: 12)
                    }
                    details(date: day, values: history.days[dayKey] ?? [], selected: true)
                    if useList {
                        otherDays
                    }
                }
                .frame(maxWidth: 480).padding(.horizontal, 16).padding(.bottom, 80)
            }
            .recordSwipeContainer()
        }
        .background(weightCanvas.ignoresSafeArea())
        .recordDeletionUndoBanner()
        .sheet(item: $editor) { route in
            let original: Weight? = if case .edit(let value) = route { value } else { nil }
            let date = original.flatMap { DiaryDay.date($0.date) } ?? day
            WeightEditorView(weights: weights, day: date, editing: original, didSave: { weight in
                day = DiaryDay.date(weight.date) ?? day
                saved(weight)
            }) { editor = nil }
        }
    }

    private var heading: some View {
        Text(L("История веса"))
            .expFont(.title3, weight: .semibold)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    // The date picker keeps all dates available, including days with no recorded weight.
    // The chronological list also lets VoiceOver navigate directly between dates with measurements.
    @ViewBuilder private var otherDays: some View {
        let keys = history.days.keys.filter { $0 != dayKey }.sorted(by: >)
        if !keys.isEmpty {
            Text(L("Вся история")).expFont(.headline).accessibilityAddTraits(.isHeader)
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(keys, id: \.self) { key in
                    if let date = DiaryDay.date(key), let values = history.days[key] {
                        details(date: date, values: values, selected: false)
                    }
                }
            }
        }
    }

    private var rowLayout: AnyLayout {
        useList ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout())
    }

    private func details(date: Date, values: [Weight], selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            rowLayout {
                Text(date.formatted(.dateTime.day().month(.wide).year().locale(weightLocale)))
                    .expFont(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if selected {
                    if !useList { Spacer() }
                    Button { editor = .add } label: {
                        Label(L("Добавить"), fixedSymbol: "plus")
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .foregroundStyle(ExpCalcStyle.link)
                    .accessibilityLabel(L("Добавить вес"))
                    .accessibilityIdentifier("weight.archive.add")
                }
            }
            if let average = WeightHistory.average(in: values) {
                rowLayout {
                    metric(L("Средний вес"), weightValue(average))
                    metric(L("За день"), WeightHistory.change(in: values).map { weightValue($0, signed: true) } ?? "—")
                }
                ForEach(values.reversed()) { weight in
                    Divider()
                    Button { editor = .edit(weight) } label: {
                        HStack(spacing: 10) {
                            rowLayout {
                                Text(weight.time ?? L("Без времени"))
                                if !useList { Spacer() }
                                Text(weightValue(weight.kg)).expFont(.body, weight: .semibold)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            ExpSymbol("pencil", size: 16).foregroundStyle(.secondary).accessibilityHidden(true)
                        }
                        .monospacedDigit().frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .multilineTextAlignment(.leading)
                    .accessibilityHint(L("Обновить вес"))
                    .accessibilityIdentifier("weight.measurement.\(weight.id)")
                    .recordSwipeDelete(.weight(weight.id), radius: 12) { delete(weight) }
                }
            } else {
                Text(L("Замеров нет")).foregroundStyle(.secondary).padding(.vertical)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .weightCard()
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).expFont(.footnote).foregroundStyle(.secondary)
            Text(value).expFont(.headline).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
