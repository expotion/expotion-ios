import ExpotionDesign
import SwiftUI

struct RoutineEditorRoute: Identifiable {
    let id = UUID()
    let date: Date
    let item: RoutineItem?
}

struct RoutineEditor: View {
    let route: RoutineEditorRoute
    let date: Date
    let save: (String, RoutineRecurrence, [Int]?) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var oneTime = false
    @State private var weekdays = Set(1...7)
    @State private var saving = false
    @State private var issue: String?
    @FocusState private var focused: Bool

    private let weekdayNames = [L("Пн"), L("Вт"), L("Ср"), L("Чт"), L("Пт"), L("Сб"), L("Вс")]
    private let titleLimit = 200
    private var recurrence: RoutineRecurrence { oneTime ? .once : .daily }
    private var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isValid: Bool { !cleanTitle.isEmpty && cleanTitle.utf16.count <= titleLimit && (recurrence == .once || !weekdays.isEmpty) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(route.item == nil ? L("Новая цель") : L("Переименовать цель"))
                        .expFont(.title2, weight: .semibold).accessibilityAddTraits(.isHeader)
                    TextField(L("Название цели"), text: $title)
                        .textInputAutocapitalization(.sentences)
                        .focused($focused)
                        .expInputSurface()
                        .accessibilityIdentifier("routine.title")
                        .submitLabel(.return)
                        .onSubmit(submit)

                    if route.item == nil {
                        Text(oneTime ? L("На выбранную дату") : L("Повторять по дням"))
                            .expFont(.subheadline, weight: .semibold)
                        Toggle(L("Разовая цель"), isOn: $oneTime)
                            .tint(ExpCalcStyle.green)
                            .expInputSurface()
                            .accessibilityIdentifier("routine.oneTime")
                        if !oneTime { weekdayPicker }
                        Text(date.formatted(.dateTime.day().month(.wide).locale(Locale.current)))
                            .expFont(.footnote).foregroundStyle(.secondary)
                            .accessibilityLabel(L("Дата начала"))
                    }

                    if let issue { Text(issue).expFont(.footnote).foregroundStyle(.red) }
                    if cleanTitle.utf16.count > titleLimit {
                        Text(L("До %lld символов", titleLimit)).expFont(.footnote).foregroundStyle(.secondary)
                    }
                    ExpPrimaryButton(title: saving ? L("Сохраняем…") : L("Сохранить"), action: submit)
                        .disabled(!isValid || saving)
                        .accessibilityIdentifier("routine.save")
                }
                .padding(20)
            }
            .background(ExpCalcStyle.canvas.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Закрыть"), systemImage: "xmark") { dismiss() }
                        .tint(.primary).disabled(saving)
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .task { title = route.item?.title ?? ""; focused = true }
    }

    private var weekdayPicker: some View {
        HStack(spacing: 4) {
            ForEach(1...7, id: \.self) { weekday in
                let selected = weekdays.contains(weekday)
                Button {
                    if selected { weekdays.remove(weekday) } else { weekdays.insert(weekday) }
                } label: {
                    Text(weekdayNames[weekday - 1])
                        .expFont(.caption, weight: .semibold)
                        .foregroundStyle(selected ? ExpCalcStyle.green : Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(selected ? ExpCalcStyle.green.opacity(0.13) : ExpCalcStyle.surface, in: .rect(cornerRadius: 9))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func submit() {
        guard isValid, !saving else { return }
        saving = true
        focused = false
        issue = nil
        Task {
            defer { saving = false }
            do {
                try await save(cleanTitle, recurrence, recurrence == .daily && weekdays.count < 7 ? weekdays.sorted() : nil)
                dismiss()
            } catch {
                issue = ConnectionRegion.inlineMessage(for: error)
            }
        }
    }
}
