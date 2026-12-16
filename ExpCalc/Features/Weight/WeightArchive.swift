import ExpotionDesign
import SwiftUI

struct WeightArchive: View {
    let weights: any WeightReading & WeightWriting
    @Binding var day: Date
    let history: WeightHistory
    let delete: (Weight) -> Void
    let saved: (Weight) -> Void
    @Environment(\.dismiss) private var dismiss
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
                Text(L("История веса")).expFont(.title3, weight: .semibold).accessibilityAddTraits(.isHeader)
                Spacer()
                ExpIconButton(title: L("Закрыть историю веса"), icon: "xmark") { dismiss() }
                    .accessibilityIdentifier("weight.archive.close")
            }
            .padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 8)
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 4) {
                        NativeWeightCalendar(day: $day, latest: history.latestByDate)
                        Text(L("Под датой — последний вес за день, кг")).expFont(.footnote).foregroundStyle(.secondary)
                    }
                    .weightCard(padding: 12)
                    details(history.days[DiaryDay.key(day)] ?? [])
                }
                .frame(maxWidth: 480).padding(.horizontal, 16).padding(.bottom, 80)
            }
            .recordSwipeContainer()
        }
        .background(weightCanvas.ignoresSafeArea())
        .recordDeletionUndoBanner()
        .sheet(item: $editor) { route in
            let original: Weight? = if case .edit(let value) = route { value } else { nil }
            WeightEditorView(weights: weights, day: day, editing: original, didSave: { weight in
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
                Button { editor = .add } label: { Label(L("Добавить"), systemImage: "plus") }
                    .foregroundStyle(ExpCalcStyle.green)
                    .accessibilityIdentifier("weight.archive.add")
            }
            if let average = WeightHistory.average(in: values) {
                HStack {
                    metric(L("Средний вес"), weightValue(average))
                    metric(L("За день"), WeightHistory.change(in: values).map { weightValue($0, signed: true) } ?? "—")
                }
                ForEach(values.reversed()) { weight in
                    Divider()
                    Button { editor = .edit(weight) } label: {
                        HStack {
                            Text(weight.time ?? L("Без времени"))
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
                Text(L("Замеров нет")).foregroundStyle(.secondary).padding(.vertical)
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
