import ExpotionDesign
import SwiftUI

struct RoutineChecklist: View {
    let model: RoutineModel
    let onMutation: () -> Void
    @Binding var editor: RoutineEditorRoute?
    @Binding var archiveItem: RoutineItem?
    @Environment(\.expUsesLargeLayout) private var large
    private let locale = Locale.current

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading

            if model.selectedItems.isEmpty {
                Text(L("На этот день пока нет целей"))
                    .expFont(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(model.selectedItems) { item in
                    if item.id != model.selectedItems.first?.id { Divider() }
                    Button { model.toggle(item, onMutation: onMutation) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            let isChecked = model.checked(item, on: model.selectedKey)
                            ExpSymbol(isChecked ? "checkmark.circle.fill" : "circle", size: large ? 28 : 20, weight: .medium)
                                .foregroundStyle(isChecked ? ExpCalcStyle.green : Color.secondary)
                                .accessibilityHidden(true)
                            Text(item.title)
                                .expFont(.body)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!model.canCheck(item))
                    .accessibilityValue(model.checked(item, on: model.selectedKey) ? L("Выполнено") : L("Не выполнено"))
                    .accessibilityIdentifier("routine.item.\(item.id)")
                    .contextMenu { actions(for: item) }
                    .accessibilityActions { if model.canEdit { actions(for: item) } }
                }
            }
        }
        .expCard(padding: 14, radius: ExpCalcStyle.mediumCardRadius)
    }

    private var heading: some View {
        let isToday = model.calendar.isDateInToday(model.selectedDay)
        let layout = large
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return layout {
            Text(isToday ? L("Сегодня") : model.selectedDay.formatted(.dateTime.day().month(.wide).locale(locale)))
                .expFont(.headline)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if !large { Spacer(minLength: 0) }
            if !isToday {
                Button { model.selectedDay = .now } label: {
                    Text(L("Сегодня")).expFont(.subheadline, weight: .medium)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.glass)
                .tint(.primary)
                .disabled(model.working)
            }
            if !model.selectedItems.isEmpty {
                let completed = model.selectedItems.filter { model.checked($0, on: model.selectedKey) }.count
                Text(L("%lld из %lld", completed, model.selectedItems.count))
                    .expFont(.caption, weight: .semibold).monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(L("Выполнено %lld из %lld", completed, model.selectedItems.count))
            }
        }
    }

    @ViewBuilder private func actions(for item: RoutineItem) -> some View {
        Button(L("Переименовать"), systemImage: "pencil") {
            editor = RoutineEditorRoute(date: model.selectedDay, item: item)
        }
        .disabled(!model.canEdit)
        Button(L("Убрать из рутины"), systemImage: "archivebox", role: .destructive) {
            archiveItem = item
        }
        .disabled(!model.canEdit)
    }
}
