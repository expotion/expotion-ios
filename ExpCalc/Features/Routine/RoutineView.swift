import ExpotionDesign
import SwiftUI

struct RoutineView<Header: View>: View {
    @Binding var createOnEntry: Bool
    let onMutation: () -> Void
    @ViewBuilder let header: () -> Header

    @State private var model: RoutineModel
    @State private var period: RoutinePeriod = .week
    @State private var editor: RoutineEditorRoute?
    @State private var archiveItem: RoutineItem?
    @Environment(\.scenePhase) private var scenePhase

    init(
        api: any RoutineManaging, createOnEntry: Binding<Bool>,
        onMutation: @escaping () -> Void = {}, @ViewBuilder header: @escaping () -> Header
    ) {
        _model = State(initialValue: RoutineModel(repository: api))
        _createOnEntry = createOnEntry
        self.onMutation = onMutation
        self.header = header
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                header()
                heading
                RoutineWeekPicker(model: model)

                if let loadError = model.loadError {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L("Не удалось загрузить рутину")).expFont(.headline)
                        Text(loadError).expFont(.footnote).foregroundStyle(.secondary)
                        Button(L("Повторить")) { model.retry() }
                            .buttonStyle(.glass).tint(.primary)
                    }
                    .expCard()
                } else if !model.loaded {
                    ProgressView().frame(maxWidth: .infinity).expCard()
                } else {
                    RoutineChecklist(model: model, onMutation: onMutation, editor: $editor, archiveItem: $archiveItem)
                    RoutineProgress(model: model, period: $period)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(ExpCalcStyle.canvas.ignoresSafeArea())
        .refreshable {
            await model.load(model.window)
            await model.loadHistory()
        }
        .onReceive(NotificationCenter.default.publisher(for: .offlineSyncFinished)) { _ in
            model.invalidate()
        }
        .task(id: model.history.revision) { await model.loadHistory() }
        .task(id: RoutineRequest(window: model.window, revision: model.revision, active: scenePhase == .active)) {
            if scenePhase == .active { await model.load(model.window) }
        }
        .onChange(of: createOnEntry, initial: true) { _, requested in
            guard requested else { return }
            createOnEntry = false
            model.selectedDay = model.today
            editor = RoutineEditorRoute(date: model.today, item: nil)
        }
        .sheet(item: $editor) { route in
            RoutineEditor(route: route, date: route.date) { title, repeatMode, repeatDays in
                try await model.save(
                    item: route.item, date: route.date, title: title, recurrence: repeatMode, weekdays: repeatDays
                )
                onMutation()
            }
        }
        .confirmationDialog(
            L("Убрать цель из рутины?"),
            isPresented: Binding(get: { archiveItem != nil }, set: { if !$0 { archiveItem = nil } }),
            titleVisibility: .visible,
            presenting: archiveItem
        ) { item in
            Button(L("Убрать"), role: .destructive) { model.archive(item, onMutation: onMutation) }
        } message: { _ in
            Text(L("Цель исчезнет с выбранного дня. Предыдущие отметки сохранятся."))
        }
        .alert(L("Не удалось сохранить"), isPresented: Binding(
            get: { model.mutationError != nil }, set: { if !$0 { model.mutationError = nil } }
        )) {
            Button(L("ОК"), role: .cancel) { model.mutationError = nil }
        } message: {
            Text(model.mutationError ?? "")
        }
    }

    private var heading: some View {
        HStack {
            Text(L("Рутина")).expFont(.largeTitle, weight: .semibold)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            ExpIconButton(title: L("Добавить цель"), icon: "plus") {
                editor = RoutineEditorRoute(date: model.selectedDay, item: nil)
            }
            .disabled(!model.canEdit)
            .accessibilityIdentifier("routine.add")
        }
    }

}

private struct RoutineRequest: Hashable {
    let window: RoutineWindow
    let revision: Int
    let active: Bool
}
