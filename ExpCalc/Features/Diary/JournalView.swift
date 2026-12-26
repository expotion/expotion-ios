import ExpotionDesign
import SwiftUI
import TipKit

struct JournalView<Header: View>: View {
    @Environment(\.featureAccess) private var features
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var model = JournalModel()
    @State private var openMealSwipe: String?
    @State private var mealRowFrames: [String: CGRect] = [:]
    @State private var showCalorieCat = false
    @State private var loadedRevision: Int?
    @State private var showGuestTip = false
    // A logout creates a new guest diary. A relaunch keeps the same guest ID.
    private var guestTip: GuestDiaryTip {
        GuestDiaryTip(id: "guest-diary-login." + (api.userID ?? "local"))
    }
    let api: APIClient
    private var source: JournalSource {
        JournalSource(diary: api.diaryRepository, targets: api.goalsRepository)
    }
    @Binding var day: Date
    @Binding var isWaterDetailOpen: Bool
    @Binding var showCalendar: Bool
    let goals: Goals?
    let goalsError: String?
    let retryGoals: () -> Void
    let revision: Int
    let goalsRevision: Int
    let addMeal: (MealType, [Entry]?) -> Void
    let editGoals: () -> Void
    let edit: (Entry) -> Void
    let onMealsChanged: () -> Void
    let onWaterChanged: () -> Void
    let onSheetDismissed: () -> Void
    let onLogin: (() -> Void)?
    let bottomInset: CGFloat
    @ViewBuilder let header: () -> Header
    @Environment(RecordDeletionUndo.self) private var deletionUndo
    @Environment(\.scenePhase) private var scenePhase

    private var key: String { DiaryDay.key(day) }
    private var shownEntries: [Entry] { model.loadedDay == key ? model.entries.filter { !deletionUndo.isHidden(.meal($0.id)) } : [] }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                header()
                diaryContent
            }
        }
        .contentMargins(.bottom, bottomInset, for: .scrollContent)
        .recordSwipeContainer()
        .background(ExpCalcStyle.canvas.ignoresSafeArea())
        .contentShape(Rectangle())
        .simultaneousGesture(daySwipe, isEnabled: openMealSwipe == nil)
        .task(id: onLogin == nil ? nil : guestTip.id) {
            guard onLogin != nil else { return }
            for await show in guestTip.shouldDisplayUpdates {
                showGuestTip = show
            }
        }
        .task(id: "\(key):\(revision):\(scenePhase)") {
            if scenePhase == .active { await load() }
        }
        .task(id: "\(key):\(goalsRevision)") {
            await model.prefetch(around: day, from: source)
        }
        .onChange(of: loadedSummary, initial: true) { _, summary in
            if let summary { model.remember(summary) }
        }
        .refreshable { await load() }
        .alert(L("Не удалось изменить запись"), isPresented: Binding(
            get: { model.mealError != nil }, set: { if !$0 { model.mealError = nil } }
        )) { Button("OK") {} } message: { Text(model.mealError ?? "") }
        .sheet(isPresented: $showCalorieCat) { CalorieCatSheet() }
        .sheet(isPresented: $showCalendar, onDismiss: onSheetDismissed) {
            DiaryCalendarSheet(day: $day) { showCalendar = false }
        }
    }

    private var diaryContent: some View {
        VStack(alignment: .leading, spacing: 22) {
            DiaryDateHeader(day: day, showCalendar: $showCalendar, move: move)

            summaryContent

            if let onLogin, showGuestTip {
                GuestDiaryPrompt(tip: guestTip) {
                    Task {
                        await deletionUndo.finishBeforeLogin()
                        onLogin()
                    }
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                Text(L("Приёмы пищи")).expFont(.title3, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
                if model.loadedDay == key && (model.issue != nil || goalsError != nil) {
                    Button(L("Показаны сохранённые данные · Обновить")) {
                        retryGoals()
                        Task { await load() }
                    }.expFont(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let issue = model.issue {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L("Не удалось загрузить дневник")).expFont(.headline)
                        Text(issue).foregroundStyle(.secondary)
                        Button(L("Повторить")) { Task { await load() } }
                            .buttonStyle(.glass)
                            .tint(.primary)
                    }.expCard()
                } else if model.loadedDay != key && model.checkedDay == key {
                    ProgressView().frame(maxWidth: .infinity).expCard()
                }
                DiaryMealsView(key: key, shownEntries: shownEntries, model: model, writer: api.diaryRepository,
                               addMeal: addMeal, edit: edit, onMealsChanged: onMealsChanged,
                               openMealSwipe: $openMealSwipe, mealRowFrames: $mealRowFrames)
            }

            if features.water {
                WaterTracker(day: day, userID: api.userID, showWater: $isWaterDetailOpen, onMutation: onWaterChanged, onDismiss: onSheetDismissed)
                    .id(key)
            }
        }
        .frame(maxWidth: textSize.isAccessibilitySize ? 680 : 560).padding(.horizontal, 16).padding(.bottom, 12)
        .frame(maxWidth: .infinity)
    }

    private var loadedSummary: DiaryDaySummary? {
        guard model.loadedDay == key, let goals else { return nil }
        return DiaryDaySummary(key: key, entries: model.entries, goals: goals)
    }

    @ViewBuilder
    private var summaryContent: some View {
        if let summary = loadedSummary ?? model.summaries[key] {
            summaryCard(summary)
        } else if let goalsError {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("Не удалось загрузить цели")).expFont(.headline)
                Text(goalsError).foregroundStyle(.secondary)
                Button(L("Повторить"), action: retryGoals)
                    .buttonStyle(.glass)
                    .tint(.primary)
            }
            .expCard()
        } else if model.issue != nil {
            Text(L("Итоги дня недоступны"))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .expCard()
        } else {
            loadingSummary
        }
    }

    private func summaryCard(_ summary: DiaryDaySummary) -> some View {
        DiarySummaryView(entries: summary.entries.filter { !deletionUndo.isHidden(.meal($0.id)) },
                    goals: summary.goals, editGoals: editGoals)
    }

    private var loadingSummary: some View {
        DiarySummaryView(entries: [], goals: goals ?? .standard, editGoals: {})
            .redacted(reason: .placeholder)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("Загрузка итогов дня"))
            .accessibilityIdentifier("diary.summaryPlaceholder")
    }

    private var daySwipe: some Gesture {
        DragGesture(minimumDistance: DiarySwipePolicy.minimumDistance, coordinateSpace: .global)
            .onEnded { value in
                let startsInMeal = mealRowFrames.values.contains { $0.contains(value.startLocation) }
                if let offset = DiarySwipePolicy.dayOffset(
                    translation: value.translation, predictedX: value.predictedEndTranslation.width,
                    startsInMeal: startsInMeal
                ) {
                    move(offset)
                }
            }
    }

    private func move(_ amount: Int) {
        guard let next = DiaryDatePolicy.adjacent(amount, to: day) else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { day = next }
    }

    private func load() async {
        // Compare settled snapshots only. Opening a day or refreshing its cache is not a meal.
        let previous = loadedRevision != revision ? loadedSummary : nil
        await model.load(day: key, from: source)
        guard !Task.isCancelled else { return }
        loadedRevision = revision
        if let previous, loadedSummary?.crossedCalorieThreshold(from: previous) == true {
            showCalorieCat = true
        }
    }
}
