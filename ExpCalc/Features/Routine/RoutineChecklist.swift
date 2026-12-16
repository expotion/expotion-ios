import ExpotionDesign
import SwiftUI

struct RoutineChecklist: View {
    let model: RoutineModel
    let onMutation: () -> Void
    @Binding var editor: RoutineEditorRoute?
    @Binding var archiveItem: RoutineItem?
    private let locale = Locale.current

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(model.calendar.isDateInToday(model.selectedDay) ? L("Сегодня") : model.selectedDay.formatted(.dateTime.day().month(.wide).locale(locale)))
                    .expFont(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if !model.calendar.isDateInToday(model.selectedDay) {
                    Button(L("Сегодня")) { model.selectedDay = .now }
                        .buttonStyle(.glass)
                        .tint(.primary)
                        .controlSize(.small)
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

            if model.selectedItems.isEmpty {
                Text(L("На этот день пока нет целей"))
                    .expFont(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(model.selectedItems) { item in
                    if item.id != model.selectedItems.first?.id { Divider() }
                    Button { model.toggle(item, onMutation: onMutation) } label: {
                        HStack(spacing: 12) {
                            let isChecked = model.checked(item, on: model.selectedKey)
                            ExpSymbol(isChecked ? "checkmark.circle.fill" : "circle", size: 20, weight: .medium)
                                .foregroundStyle(isChecked ? ExpCalcStyle.green : Color.secondary)
                                .accessibilityHidden(true)
                            Text(item.title)
                                .expFont(.body)
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!model.canCheck(item))
                    .accessibilityValue(model.checked(item, on: model.selectedKey) ? L("Выполнено") : L("Не выполнено"))
                    .accessibilityIdentifier("routine.item.\(item.id)")
                    .contextMenu {
                        Button(L("Переименовать"), systemImage: "pencil") { editor = RoutineEditorRoute(date: model.selectedDay, item: item) }
                            .disabled(!model.canEdit)
                        Button(L("Убрать из рутины"), systemImage: "archivebox", role: .destructive) { archiveItem = item }
                            .disabled(!model.canEdit)
                    }
                }
            }
        }
        .expCard(padding: 14, radius: ExpCalcStyle.mediumCardRadius)
    }
}
