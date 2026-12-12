import TipKit
import SwiftUI
import UIKit

struct TrackerView: View {
    @State var api: APIClient
    let email: String
    let onLogout: () -> Void
    var onLogin: (() -> Void)? = nil

    @AppStorage("expcalc.proMode") private var isProMode = false
    @AppStorage("expcalc.nutritionActivity.enabled") private var showsNutritionActivity = false
    @State private var nutritionSurfaces = NutritionSurfaces()
    @State private var nutritionDateRevision = 0
    @State private var routineRevision = 0
    @State private var routineShortcutID: UUID?
    @State private var createRoutineOnEntry = false
    @State private var deferredShortcut: NutritionShortcutRouter.Request?
    @State private var opensMenuOnSearchEntry = false
    @State private var signingOut = false
    @State private var pendingLogout = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(NutritionShortcutRouter.self) private var shortcuts
    @State private var shortcutSearchID: UUID?
    @State private var isDiaryCalendarOpen = false
    @State private var deletionUndo = RecordDeletionUndo()
    @State private var day = Date.now
    @State private var todayKey = DiaryDay.key(.now)
    @State private var activeTab: TrackerTab = .diary
    @State private var profilePath: [ProfileRoute] = []
    @State private var isWaterDetailOpen = false
    @State private var isFoodSearchOpen = false
    @State private var opensScannerOnSearchEntry = false
    @State private var isEntryScannerVisible = false
    @State private var selectedMeal: MealType?
    private var mealAPI: APIClient {
        if let selectedMeal { return api.forMeal(selectedMeal) }
        return api
    }
    @State private var foodDiarySnapshot: FoodDiarySnapshot?
    @State private var sheet: TrackerSheet?
    @State private var isGoalsEditorOpen = false
    @State private var opensFoodSearchAfterSheet = false
    @State private var revision = 0
    @State private var goalDay: String?
    @State private var dailyGoals: Goals?
    @State private var currentGoals: Goals?
    @State private var goalsRevision = 0
    @State private var goalsError: String?

    private static let appIcon: Image = {
        let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any]
        let primaryIcon = icons?["CFBundlePrimaryIcon"] as? [String: Any]
        let iconFiles = primaryIcon?["CFBundleIconFiles"] as? [String]
        if let iconName = iconFiles?.last, let icon = UIImage(named: iconName) {
            return Image(uiImage: icon)
        }
        return Image("ExpCalcMark")
    }()

    private var selectedDay: String { DiaryDay.key(day) }

    var body: some View {
        ZStack {
            mainScreen
                .ignoresSafeArea(.keyboard, edges: isFoodSearchOpen ? .bottom : [])
                .opacity(isFoodSearchOpen && !isEntryScannerVisible ? 0 : 1)
                .accessibilityHidden(isFoodSearchOpen)
                .allowsHitTesting(!isFoodSearchOpen)

            if isFoodSearchOpen {
                AddFoodView(
                    api: mealAPI,
                    day: DiaryDay.key(day),
                    opensScanner: opensScannerOnSearchEntry,
                    trackerSearch: TrackerSearchContext(close: closeFoodSearch, opensMenu: opensMenuOnSearchEntry),
                    diarySnapshot: foodDiarySnapshot,
                    focusesSearchOnEntry: !opensMenuOnSearchEntry,
                    onScannerVisibility: { isEntryScannerVisible = $0 },
                    onSaved: refresh
                )
                .id(shortcutSearchID)
                .recordDeletionUndoBanner(bottomPadding: ExpCalcStyle.composerScrollInset)
                .background {
                    if !isEntryScannerVisible { ExpCalcStyle.canvas.ignoresSafeArea() }
                }
                .transition(opensScannerOnSearchEntry ? .opacity : .identity)
            }
        }
        .background(ExpCalcStyle.canvas.ignoresSafeArea())
        .task(id: "\(selectedDay):\(goalsRevision):\(scenePhase)") {
            if scenePhase == .active { await loadGoals() }
        }
        .task(id: "\(revision):\(goalsRevision):\(nutritionDateRevision):\(routineRevision):\(scenePhase):\(showsNutritionActivity):\(isProMode)") {
            if scenePhase == .active && !signingOut {
                await nutritionSurfaces.refresh(api: api, liveEnabled: showsNutritionActivity, isProMode: isProMode, revision: revision)
            }
        }
        .alert("Остались несохранённые изменения", isPresented: $pendingLogout) {
            Button("Понятно", role: .cancel) {}
        } message: {
            Text("Дождитесь синхронизации дневника перед выходом.")
        }
        .onReceive(NotificationCenter.default.publisher(for: .offlineSyncFinished)) { _ in
            guard !signingOut else { return }
            // Refresh snapshots without dismissing an open editor.
            revision += 1
            goalsRevision += 1
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refreshDiaryDate()
            nutritionDateRevision += 1
        }
        .onChange(of: shortcuts.pending, initial: true) { _, _ in openPendingShortcut() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { refreshDiaryDate() }
            openPendingShortcut()
        }
        .fullScreenCover(isPresented: $isGoalsEditorOpen, onDismiss: showPendingPresentation) {
            goalsEditor
        }
        .sheet(isPresented: Binding(
            get: { sheet != nil },
            set: { if !$0 { sheet = nil } }
        ), onDismiss: showPendingPresentation) {
            if let route = sheet {
                Group {
                    if case .voice = route {
                        popup(route)
                    } else {
                        popup(route).presentationDetents(route.detents(expert: isProMode))
                    }
                }
                .presentationCornerRadius(28)
                .presentationDragIndicator(.hidden)
                .presentationBackground(ExpCalcStyle.canvas)
            }
        }
        .environment(deletionUndo)
    }

    private var mainScreen: some View {
        TabView(selection: $activeTab) {
            Tab(TrackerTab.diary.title, systemImage: TrackerTab.diary.icon, value: .diary) {
                JournalView(
                    api: api, day: $day, isWaterDetailOpen: $isWaterDetailOpen, showCalendar: $isDiaryCalendarOpen,
                    goals: goalDay == selectedDay ? dailyGoals : nil,
                    goalsError: goalsError, retryGoals: { Task { await loadGoals() } },
                    revision: revision, goalsRevision: goalsRevision,
                    addMeal: { meal, entries in
                        selectedMeal = meal
                        foodDiarySnapshot = FoodDiarySnapshot(
                            entries: entries, goals: goalDay == selectedDay ? dailyGoals : nil
                        )
                        isFoodSearchOpen = true
                    }, editGoals: { isGoalsEditorOpen = true },
                    edit: { sheet = .edit($0) },
                    onMealsChanged: { revision += 1 },
                    onWaterChanged: { nutritionSurfaces.refreshWater(userID: api.userID) },
                    onSheetDismissed: showPendingPresentation,
                    onLogin: onLogin,
                    bottomInset: contentInset,
                    header: { if isProMode { tabControl } }
                )
                .recordDeletionUndoBanner(bottomPadding: undoBottomPadding, isEnabled: !isWaterDetailOpen)
                .toolbar(tabBarVisibility, for: .tabBar)
            }
            Tab(TrackerTab.dashboard.title, systemImage: TrackerTab.dashboard.icon, value: .dashboard) {
                DashboardView(api: api, revision: revision, isProMode: isProMode, back: { activeTab = .diary }, addWeight: { sheet = .weight($0 ?? day) }, onWeightChanged: { revision += 1 }, bottomInset: contentInset) {
                    if isProMode { tabControl }
                }
                .recordDeletionUndoBanner(bottomPadding: undoBottomPadding)
                .toolbar(tabBarVisibility, for: .tabBar)
            }
            if isProMode {
                Tab(TrackerTab.routine.title, systemImage: TrackerTab.routine.icon, value: .routine) {
                    RoutineView(api: api, createOnEntry: $createRoutineOnEntry, onMutation: { routineRevision += 1 }) { tabControl }
                        .id(routineShortcutID)
                        .toolbar(tabBarVisibility, for: .tabBar)
                }
            }
            Tab(TrackerTab.profile.title, systemImage: TrackerTab.profile.icon, value: .profile) {
                profileTab
                    .recordDeletionUndoBanner(bottomPadding: undoBottomPadding)
                    .toolbar(tabBarVisibility, for: .tabBar)
            }
        }
        .onChange(of: isProMode) { _, enabled in
            if !enabled && activeTab == .routine { activeTab = .diary }
        }
        .overlay(alignment: .bottom) {
            if isProMode && activeTab != .routine && (activeTab != .profile || profilePath.isEmpty) {
                TrackerComposer(select: selectAction) {
                    Button { isFoodSearchOpen = true } label: {
                        Text("Поиск продукта")
                            .expFont(.body)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: ExpCalcStyle.searchControlSize, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tracker.search")
                }
            }
        }
    }

    private var tabBarVisibility: Visibility { isProMode ? .hidden : .visible }
    private var undoBottomPadding: CGFloat { isProMode ? ExpCalcStyle.composerScrollInset : 8 }
    private var contentInset: CGFloat { isProMode ? ExpCalcStyle.composerScrollInset : 0 }

    private var tabControl: some View {
        HStack(spacing: 2) {
            ForEach(TrackerTab.allCases, id: \.self) { tab in
                let isSelected = activeTab == tab
                Button {
                    activeTab = tab
                } label: {
                    Image(systemName: tab.icon)
                        .font(.system(size: 19, weight: isSelected ? .semibold : .medium))
                        .symbolVariant(isSelected ? .fill : .none)
                        .foregroundStyle(isSelected ? ExpCalcStyle.green : Color.primary)
                        .frame(width: 44, height: 44)
                        .background(isSelected ? ExpCalcStyle.green.opacity(0.10) : .clear, in: .circle)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("tracker.tab.\(tab.rawValue)")
            }
        }
        .padding(4)
        .glassEffect(.regular, in: .capsule)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
    }

    private func selectAction(_ action: TrackerQuickAction) {
        switch action {
        case .weight: sheet = .weight(day)
        case .recipe: sheet = .recipe
        case .product: sheet = .product
        case .voice: sheet = .voice
        case .barcode:
            opensScannerOnSearchEntry = true
            foodDiarySnapshot = nil
            if sheet == nil {
                showFoodSearch()
            } else {
                opensFoodSearchAfterSheet = true
                sheet = nil
            }
        }
    }

    private func openPendingShortcut() {
        guard scenePhase == .active, let request = shortcuts.takePendingRequest() else { return }

        let waitsForDismissal = sheet != nil || isGoalsEditorOpen || isDiaryCalendarOpen || isWaterDetailOpen
        if !Calendar.current.isDateInToday(day) { day = .now }
        activeTab = .diary
        isDiaryCalendarOpen = false
        isWaterDetailOpen = false
        closeFoodSearch()

        opensFoodSearchAfterSheet = false
        sheet = nil
        isGoalsEditorOpen = false

        if waitsForDismissal || deferredShortcut != nil {
            deferredShortcut = request
            return
        }
        presentShortcut(request)
    }

    private func presentShortcut(_ request: NutritionShortcutRouter.Request) {
        switch request.shortcut {
        case .diary:
            break
        case .routine, .addRoutine:
            if isProMode {
                createRoutineOnEntry = request.shortcut == .addRoutine
                routineShortcutID = request.id
                activeTab = .routine
            } else {
                activeTab = .profile
                profilePath = [.proSettings]
            }
        case .weight:
            sheet = .weight(.now)
        case .voice:
            sheet = .voice
        case .water:
            isWaterDetailOpen = true
        case .meal, .barcode, .breakfast, .lunch, .dinner, .snack, .more:
            shortcutSearchID = request.id
            selectedMeal = MealType(rawValue: request.shortcut.rawValue)
            opensScannerOnSearchEntry = request.shortcut == .barcode
            opensMenuOnSearchEntry = request.shortcut == .more
            showFoodSearch()
        }
    }

    private func closeFoodSearch() {
        isFoodSearchOpen = false
        opensMenuOnSearchEntry = false
        opensScannerOnSearchEntry = false
        isEntryScannerVisible = false
        foodDiarySnapshot = nil
        selectedMeal = nil
    }

    private var profileTab: some View {
        NavigationStack(path: $profilePath) {
            profile
                .navigationTitle("Профиль")
                .toolbar(isProMode ? .hidden : .visible, for: .navigationBar)
                .navigationDestination(for: ProfileRoute.self) { route in
                    switch route {
                    case .account:
                        ProfileAccountView(icon: Self.appIcon, email: email, onLogout: signOut)
                    case .proSettings:
                        TrackerProSettings(isEnabled: $isProMode)
                    case .cache:
                        CacheSettings(api: api)
                    case .activitySettings:
                        TrackerActivitySettings(
                            isEnabled: Binding(
                                get: { showsNutritionActivity },
                                set: { enabled in
                                    nutritionSurfaces.resetActivityPreference()
                                    showsNutritionActivity = enabled
                                }
                            ),
                            isProMode: isProMode,
                            error: nutritionSurfaces.error
                        )
                    }
                }
        }
    }

    private var profile: some View {
        List {
            if isProMode {
                tabControl
                    .listRowInsets(.init())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Section {
                if let onLogin {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Войдите, чтобы сохранить данные").expFont(.headline)
                        ExpPrimaryButton(title: "Войти") {
                            Task {
                                await deletionUndo.finishBeforeLogin()
                                onLogin()
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("profile.login")
                    }
                    .padding(.vertical, 6)
                } else {
                    NavigationLink(value: ProfileRoute.account) {
                        ProfileIdentityRow(icon: Self.appIcon, email: email)
                    }
                    .accessibilityIdentifier("profile.account")
                }
            }

            Section {
                NavigationLink(value: ProfileRoute.proSettings) {
                    ProfileSettingRow(title: "Режим эксперта", icon: "slider.horizontal.3", color: .blue)
                }
                .accessibilityIdentifier("profile.proSettings")
                NavigationLink(value: ProfileRoute.activitySettings) {
                    ProfileSettingRow(title: "Эфир активности", icon: "waveform.path", color: ExpCalcStyle.green)
                }
                .accessibilityIdentifier("profile.activitySettings")
                NavigationLink(value: ProfileRoute.cache) {
                    ProfileSettingRow(title: "Использование памяти", icon: "internaldrive.fill", color: .indigo)
                }
                .accessibilityIdentifier("profile.cache")
                Button { isGoalsEditorOpen = true } label: {
                    ProfileSettingRow(title: "Цели", icon: "target", color: ExpCalcStyle.green, showsChevron: true)
                }
                .buttonStyle(.plain)
                .disabled(currentGoals == nil)
                if let goalsError {
                    Button { Task { await loadGoals() } } label: {
                        ProfileSettingRow(title: "Повторить загрузку целей", icon: "arrow.clockwise", color: .blue)
                    }
                    .buttonStyle(.plain)
                    Text(goalsError).expFont(.footnote).foregroundStyle(.secondary)
                }
                if onLogin == nil {
                    Button(role: .destructive, action: signOut) {
                        ProfileSettingRow(title: "Выйти", icon: "rectangle.portrait.and.arrow.right", color: .red)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("profile.logout")
                }
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.bottom, contentInset, for: .scrollContent)
        .contentMargins(.top, 0, for: .scrollContent)
    }

    @ViewBuilder
    private func popup(_ route: TrackerSheet) -> some View {
        switch route {
        case .portion(let product):
            AddFoodView(api: mealAPI, day: DiaryDay.key(day), initialProduct: product, onSaved: refresh)
        case .edit(let entry):
            EditFoodEntryView(api: api, entry: entry, onSaved: refresh, onDeleted: { revision += 1 })
        case .product:
            ProductCreationSheet(api: mealAPI, day: selectedDay, onPortionSaved: refresh) { product in
                AddFoodView(api: mealAPI, day: DiaryDay.key(day), initialProduct: product, onSaved: refresh)
            }
        case .weight(let measurementDay):
            WeightEditorView(api: api, day: measurementDay, onSaved: refresh)
        case .voice:
            VoiceMealEditorView(api: mealAPI, day: DiaryDay.key(day), onSaved: refresh)
        case .recipe:
            RecipeEditorView(api: api) { sheet = .portion($0) }
        }
    }

    @ViewBuilder private var goalsEditor: some View {
        if let currentGoals {
            GoalsEditorView(api: api, goals: currentGoals) { updated in
                self.currentGoals = updated
                if selectedDay == DiaryDay.key(.now) {
                    goalDay = selectedDay
                    dailyGoals = updated
                }
                isGoalsEditorOpen = false
                goalsRevision += 1
            }
        }
    }

    private func refreshDiaryDate() {
        let now = Date.now
        let dateKey = DiaryDay.key(now)
        guard todayKey != dateKey else { return }
        if selectedDay == todayKey { day = now }
        todayKey = dateKey
    }

    private func loadGoals() async {
        let requestedDay = selectedDay
        let requestedRevision = goalsRevision
        if goalDay != requestedDay, let saved = await api.diary.cachedGoals(requestedDay) {
            guard !Task.isCancelled, selectedDay == requestedDay, goalsRevision == requestedRevision else { return }
            goalDay = requestedDay
            dailyGoals = saved.daily
            currentGoals = saved.current
        }
        goalsError = nil
        do {
            let snapshot = try await api.goals(date: requestedDay)
            guard !Task.isCancelled, selectedDay == requestedDay, goalsRevision == requestedRevision else { return }
            goalDay = requestedDay
            dailyGoals = snapshot.daily
            currentGoals = snapshot.current
        } catch {
            guard !Task.isCancelled, selectedDay == requestedDay, goalsRevision == requestedRevision else { return }
            goalsError = ConnectionRegion.inlineMessage(for: error)
        }
    }

    private func signOut() {
        guard !signingOut else { return }
        signingOut = true
        Task {
            guard await OfflineStore.shared.pendingCount(api: api) == 0 else {
                signingOut = false
                pendingLogout = true
                return
            }
            showsNutritionActivity = false
            ProductSearchCache.shared.clear()
            await api.diary.signOut()
            nutritionSurfaces.signOut()
            onLogout()
        }
    }

    private func refresh() {
        sheet = nil
        revision += 1
    }

    private func showPendingPresentation() {
        guard sheet == nil, !isGoalsEditorOpen, !isWaterDetailOpen, !isDiaryCalendarOpen else { return }
        if let request = deferredShortcut {
            deferredShortcut = nil
            presentShortcut(request)
            return
        }
        guard opensFoodSearchAfterSheet else { return }
        opensFoodSearchAfterSheet = false
        showFoodSearch()
    }

    private func showFoodSearch() {
        withAnimation(opensScannerOnSearchEntry ? .easeInOut(duration: 0.25) : nil) {
            isEntryScannerVisible = opensScannerOnSearchEntry
            isFoodSearchOpen = true
        }
    }
}

private enum ProfileRoute: Hashable {
    case account, proSettings, activitySettings, cache
}

private struct ProfileIdentityRow: View {
    let icon: Image
    let email: String

    var body: some View {
        HStack(spacing: 12) {
            icon.resizable().scaledToFit().frame(width: 48, height: 48)
                .clipShape(.rect(cornerRadius: 12)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("ExpCalc").expFont(.headline)
                if !email.isEmpty {
                    Text(email).expFont(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 7)
    }
}

private struct ProfileAccountView: View {
    let icon: Image
    let email: String
    let onLogout: () -> Void
    @State private var confirmingDeletion = false
    @State private var showingDeletionAvailability = false

    var body: some View {
        List {
            Section {
                ProfileIdentityRow(icon: icon, email: email)
            }
            Section {
                Button(role: .destructive, action: onLogout) {
                    ProfileSettingRow(title: "Выйти из аккаунта", icon: "rectangle.portrait.and.arrow.right", color: .red)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("account.logout")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Аккаунт")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom) {
            Button(role: .destructive) {
                confirmingDeletion = true
            } label: {
                ProfileSettingRow(title: "Удалить аккаунт", icon: "trash", color: .red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .accessibilityIdentifier("profile.deleteAccount")
        }
        .alert("Удалить аккаунт ExpCalc?", isPresented: $confirmingDeletion) {
            Button("Удалить аккаунт", role: .destructive) {
                showingDeletionAvailability = true
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Данные твоего аккаунта, включая записи дневника, историю веса и воды, будут удалены без возможности восстановления.")
        }
        .alert("Удаление аккаунта пока недоступно", isPresented: $showingDeletionAvailability) {
            Button("ОК", role: .cancel) {}
        }
    }
}

private struct ProfileSettingRow: View {
    let title: String
    let icon: String
    let color: Color
    var showsChevron = false

    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color, in: .rect(cornerRadius: 7))
                .accessibilityHidden(true)
            Text(title)
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            if showsChevron {
                ExpSymbol("chevron.right", size: 13, weight: .semibold)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 33)
        .contentShape(Rectangle())
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 43 }
    }
}

private enum TrackerTab: String, CaseIterable {
    case diary, dashboard, routine, profile

    var title: String {
        switch self {
        case .diary: "Дневник"
        case .dashboard: "Дашборд"
        case .routine: "Рутина"
        case .profile: "Профиль"
        }
    }

    var icon: String {
        switch self {
        case .diary: "book"
        case .dashboard: "chart.xyaxis.line"
        case .routine: "checklist"
        case .profile: "person.crop.circle"
        }
    }
}

private enum TrackerSheet {
    case portion(Product), edit(Entry), product, weight(Date), voice, recipe

    func detents(expert: Bool) -> Set<PresentationDetent> {
        switch self {
        case .weight: [.height(expert ? 410 : 330), .large]
        default: [.large]
        }
    }
}

private struct JournalView<Header: View>: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var collapsedMeals: Set<MealType> = []
    @State private var changing: Set<String> = []
    @State private var mealError: String?
    @State private var openMealSwipe: String?
    @State private var mealRowFrames: [String: CGRect] = [:]
    @State private var showGuestTip = false
    // A logout creates a new guest diary. A relaunch keeps the same guest ID.
    private var guestTip: GuestDiaryTip {
        GuestDiaryTip(id: "guest-diary-login." + (api.userID ?? "local"))
    }
    @State private var summaryCache: [String: DaySummary] = [:]
    @ScaledMetric(relativeTo: .caption) private var dateTextHeight: CGFloat = 22
    let api: APIClient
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
    @State private var entries: [Entry] = []
    @Environment(RecordDeletionUndo.self) private var deletionUndo
    @Environment(\.scenePhase) private var scenePhase
    @State private var checkedDay: String?
    @State private var loadedDay: String?
    @State private var issue: String?

    private var key: String { DiaryDay.key(day) }
    private var dateControlHeight: CGFloat { max(ExpCalcStyle.dayControlSize, dateTextHeight) }
    private var shownEntries: [Entry] { loadedDay == key ? entries.filter { !deletionUndo.isHidden(.meal($0.id)) } : [] }
    private var isToday: Bool { Calendar.current.isDateInToday(day) }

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
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
            await prefetchSummaries()
        }
        .onChange(of: loadedSummary, initial: true) { _, summary in
            if let summary { summaryCache[summary.key] = summary }
        }
        .refreshable { await load() }
        .onChange(of: key) { collapsedMeals.removeAll() }
        .alert("Не удалось изменить запись", isPresented: Binding(
            get: { mealError != nil }, set: { if !$0 { mealError = nil } }
        )) { Button("OK") {} } message: { Text(mealError ?? "") }
        .sheet(isPresented: $showCalendar, onDismiss: onSheetDismissed) {
            DiaryCalendarSheet(day: $day) { showCalendar = false }
        }
    }

    private var diaryContent: some View {
    VStack(alignment: .leading, spacing: 22) {
        let dateLayout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 6))
        dateLayout {
            VStack(alignment: .leading, spacing: 3) {
                Text(isToday ? "Сегодня" : day.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "ru_RU"))))
                    .expFont(.caption, weight: .semibold).foregroundStyle(.secondary)
                    .accessibilityIdentifier("diary.day")
                ViewThatFits(in: .horizontal) {
                    Text(day, format: .dateTime.day().month(.wide).locale(Locale(identifier: "ru_RU")))
                        .fixedSize(horizontal: true, vertical: false)
                    Text(day, format: .dateTime.day().month(.abbreviated).locale(Locale(identifier: "ru_RU")))
                }
                .expFont(.title3, weight: .semibold)
            }
            if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
            HStack(spacing: 6) {
                ExpIconButton(title: "Предыдущий день", icon: "chevron.left", size: ExpCalcStyle.dayControlSize) { move(-1) }
                Button { showCalendar = true } label: {
                    ViewThatFits(in: .horizontal) {
                        Label(isToday ? "Сегодня" : "Дата", fixedSymbol: "calendar", size: 14)
                            .fixedSize(horizontal: true, vertical: false)
                        ExpSymbol("calendar", size: 14)
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: dateControlHeight)
                }
                .expFont(.caption, weight: .medium)
                .foregroundStyle(.primary)
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityLabel(isToday ? "Сегодня" : "Дата")
                .accessibilityIdentifier("diary.calendar")
                ExpIconButton(title: "Следующий день", icon: "chevron.right", size: ExpCalcStyle.dayControlSize) { move(1) }
                    .disabled(isToday).opacity(isToday ? 0.45 : 1)
            }
        }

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
            Text("Приёмы пищи").expFont(.title3, weight: .semibold)
            if loadedDay == key && (issue != nil || goalsError != nil) {
                Button("Показаны сохранённые данные · Обновить") {
                    retryGoals()
                    Task { await load() }
                }.expFont(.caption).foregroundStyle(.secondary)
            } else if let issue {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Не удалось загрузить дневник").expFont(.headline)
                    Text(issue).foregroundStyle(.secondary)
                    Button("Повторить") { Task { await load() } }
                        .buttonStyle(.glass)
                        .tint(.primary)
                }.expCard()
            } else if loadedDay != key && checkedDay == key {
                ProgressView().frame(maxWidth: .infinity).expCard()
            }
            let groups = Dictionary(grouping: shownEntries) { $0.resolvedMeal ?? .breakfast }
            VStack(spacing: ExpCalcStyle.productCardSpacing) {
                ForEach(MealType.allCases, id: \.self) { meal in
                    mealSection(meal, rows: groups[meal] ?? [])
                }
            }
        }

        WaterTracker(day: day, userID: api.userID, showWater: $isWaterDetailOpen, onMutation: onWaterChanged, onDismiss: onSheetDismissed)
            .id(key)
    }
    .frame(maxWidth: textSize.isAccessibilitySize ? 680 : 560).padding(.horizontal, 16).padding(.bottom, 12)
    .frame(maxWidth: .infinity)
    }

    private var loadedSummary: DaySummary? {
        guard loadedDay == key, let goals else { return nil }
        return DaySummary(key: key, entries: entries, goals: goals)
    }

    @ViewBuilder
    private var summaryContent: some View {
        if let summary = loadedSummary ?? summaryCache[key] {
            summaryCard(summary)
        } else if let goalsError {
            VStack(alignment: .leading, spacing: 10) {
                Text("Не удалось загрузить цели").expFont(.headline)
                Text(goalsError).foregroundStyle(.secondary)
                Button("Повторить", action: retryGoals)
                    .buttonStyle(.glass)
                    .tint(.primary)
            }
            .expCard()
        } else if issue != nil {
            Text("Итоги дня недоступны")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .expCard()
        } else {
            loadingSummary
        }
    }

    private func summaryCard(_ summary: DaySummary) -> some View {
        SummaryView(entries: summary.entries.filter { !deletionUndo.isHidden(.meal($0.id)) },
                    goals: summary.goals, editGoals: editGoals)
    }

    private var loadingSummary: some View {
        SummaryView(entries: [], goals: goals ?? .standard, editGoals: {})
            .redacted(reason: .placeholder)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Загрузка итогов дня")
            .accessibilityIdentifier("diary.summaryPlaceholder")
    }

    private var daySwipe: some Gesture {
        DragGesture(minimumDistance: 15, coordinateSpace: .global)
            .onEnded { value in
                let x = value.translation.width
                guard abs(x) > abs(value.translation.height) * 1.3 else { return }
                let predicted = value.predictedEndTranslation.width
                let passedThreshold = abs(x) >= 55 || (abs(x) >= 24 && abs(predicted) >= 100 && x * predicted > 0)
                guard passedThreshold else { return }

                // Leave the entire trailing gesture to the row, including full swipe.
                if x < 0 && mealRowFrames.values.contains(where: { $0.contains(value.startLocation) }) { return }
                move(x > 0 ? -1 : 1)
            }
    }

    private struct DaySummary: Equatable, Sendable {
        let key: String
        let entries: [Entry]
        let goals: Goals
    }

    private func prefetchSummaries() async {
        let selectedKey = key
        let neighbors = [-1, 1].compactMap { adjacentDay($0).map(DiaryDay.key) }
        let visible = Set(neighbors + [selectedKey])
        summaryCache = summaryCache.filter { visible.contains($0.key) }
        let client = api
        await withTaskGroup(of: DaySummary?.self) { group in
            for neighbor in neighbors {
                group.addTask {
                    do {
                        async let entries = client.entries(date: neighbor)
                        async let goals = client.goals(date: neighbor)
                        return try await DaySummary(key: neighbor, entries: entries, goals: goals.daily)
                    } catch { return nil }
                }
            }
            for await summary in group {
                guard !Task.isCancelled, key == selectedKey else { return }
                if let summary { summaryCache[summary.key] = summary }
            }
        }
    }

    private func mealSection(_ meal: MealType, rows: [Entry]) -> some View {
        let expanded = !collapsedMeals.contains(meal)
        let inset = ExpCalcStyle.diaryCardContentInset
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    if rows.isEmpty { openSearch(meal) }
                    else if expanded { collapsedMeals.insert(meal) }
                    else { collapsedMeals.remove(meal) }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(meal.title).expFont(.headline)
                            if !rows.isEmpty {
                                ExpSymbol(expanded ? "chevron.down" : "chevron.right", size: 12, weight: .semibold).foregroundStyle(.secondary)
                            }
                        }
                        if !rows.isEmpty {
                            Text(mealSummary(rows)).expFont(.caption).foregroundStyle(.secondary)
                        } else if loadedDay == key {
                            Text("Нет записей").expFont(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("meal.\(meal.rawValue)")
                .accessibilityHint(rows.isEmpty ? "Добавить продукт" : expanded ? "Свернуть" : "Раскрыть")
                ExpPrimaryButton(title: "Добавить продукт · \(meal.title)", icon: "plus", iconOnly: true, diameter: 44) {
                    openSearch(meal)
                }
                .accessibilityIdentifier("meal.add.\(meal.rawValue)")
            }
            .padding(.horizontal, inset).padding(.vertical, 12)
            if expanded {
                ForEach(rows) { entry in
                    Divider().padding(.horizontal, inset)
                    entryCard(entry, meal: meal)
                }
            }
        }
        .expCard(padding: 0)
        .clipShape(.rect(cornerRadius: ExpCalcStyle.largeCardRadius))
    }

    private func mealSummary(_ rows: [Entry]) -> String {
        func total(_ field: KeyPath<Product, Double?>) -> String {
            let values = rows.compactMap { $0.product.diaryNutrient(field, grams: $0.grams) }
            guard values.count == rows.count else { return "—" }
            let precision = field == \Product.caloriesPer100g ? 0 : 1
            return diaryNumber(values.reduce(0, +), digits: 0...precision)
        }
        return "\(total(\.caloriesPer100g)) ккал  ·  Б \(total(\.proteinPer100g))  Ж \(total(\.fatPer100g))  У \(total(\.carbsPer100g))"
    }

    private func openSearch(_ meal: MealType) {
        collapsedMeals.remove(meal)
        addMeal(meal, loadedDay == key && issue == nil ? entries : nil)
    }

    private func changeEntry(_ entry: Entry, to meal: MealType, duplicate: Bool = false) {
        guard changing.insert(entry.id).inserted else { return }
        Task {
            defer { changing.remove(entry.id) }
            do {
                if duplicate {
                    _ = try await api.forMeal(meal).addEntry(productID: entry.product.id, grams: entry.grams, date: entry.date)
                } else {
                    _ = try await api.moveEntry(entry, to: meal)
                }
                if key == entry.date { collapsedMeals.remove(meal) }
                onMealsChanged()
            } catch {
                mealError = ConnectionRegion.inlineMessage(for: error)
            }
        }
    }

    private func deleteMealEntry(_ entry: Entry) {
        deletionUndo.schedule(.meal(entry.id), title: "Запись питания удалена") {
            try await api.deleteEntry(id: entry.id, date: entry.date)
            onMealsChanged()
        }
    }

    private func entryCard(_ entry: Entry, meal: MealType) -> some View {
        let entryLayout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        let calorieLayout = textSize.isAccessibilitySize
            ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 5))
            : AnyLayout(VStackLayout(alignment: .trailing, spacing: 0))
        return HStack(spacing: 12) {
            Button { edit(entry) } label: {
                entryLayout {
                    VStack(alignment: .leading, spacing: 5) {
                        let brand = Text(ProductLimits.brand(entry.product.brand).map { " · \($0)" } ?? "")
                            .fontWeight(.regular).foregroundStyle(.secondary)
                        Text("\(ProductLimits.name(entry.product.name))\(brand)").expFont(.subheadline, weight: .regular)
                        Text("\(diaryNumber(entry.grams, digits: 0...3)) г  ·  Б \(portion(\.proteinPer100g, entry))  Ж \(portion(\.fatPer100g, entry))  У \(portion(\.carbsPer100g, entry))")
                            .expFont(.caption).foregroundStyle(.secondary)
                    }
                    if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
                    calorieLayout {
                        Text(portion(\.caloriesPer100g, entry, digits: 0))
                            .expFont(.subheadline, weight: .medium)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text("ккал").expFont(.caption2).foregroundStyle(.secondary)
                    }.monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, ExpCalcStyle.diaryCardContentInset)
        .background(ExpCalcStyle.surface)
        .contextMenu {
            Menu("Перенести", systemImage: "arrow.right") {
                ForEach(MealType.allCases.filter { $0 != meal }, id: \.self) { target in
                    Button(target.title) { changeEntry(entry, to: target) }
                        .accessibilityIdentifier("meal.move.\(target.rawValue)")
                }
            }
            Button("Дублировать", systemImage: "plus.square.on.square") {
                changeEntry(entry, to: meal, duplicate: true)
            }
            Button("Удалить", systemImage: "trash", role: .destructive) { deleteMealEntry(entry) }
                .tint(.red)
        }
        .tint(.primary)
        .recordSwipeDelete(.meal(entry.id), radius: 0, onPresentationChanged: { presented in
            if presented { openMealSwipe = entry.id }
            else if openMealSwipe == entry.id { openMealSwipe = nil }
        }) { deleteMealEntry(entry) }
        .disabled(changing.contains(entry.id))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            mealRowFrames[entry.id] = frame
        }
        .onDisappear {
            mealRowFrames[entry.id] = nil
            if openMealSwipe == entry.id { openMealSwipe = nil }
        }
    }

    private func portion(_ field: KeyPath<Product, Double?>, _ entry: Entry, digits: Int = 1) -> String {
        entry.product.diaryNutrient(field, grams: entry.grams).map {
            diaryNumber($0, digits: digits...digits)
        } ?? "—"
    }

    private func move(_ amount: Int) {
        guard let next = adjacentDay(amount) else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { day = next }
    }

    private func adjacentDay(_ amount: Int) -> Date? {
        guard let next = Calendar.current.date(byAdding: .day, value: amount, to: day),
              Calendar.current.startOfDay(for: next) <= Calendar.current.startOfDay(for: .now)
        else { return nil }
        return next
    }

    private func load() async {
        let requestedDay = key
        let saved = await api.diary.cachedEntries(requestedDay)
        guard !Task.isCancelled, requestedDay == key else { return }
        if let saved {
            entries = saved
            loadedDay = requestedDay
        }
        checkedDay = requestedDay
        issue = nil
        do {
            let result = try await api.entries(date: requestedDay)
            guard !Task.isCancelled, requestedDay == key else { return }
            loadedDay = requestedDay
            entries = result
        } catch {
            guard !Task.isCancelled, requestedDay == key else { return }
            issue = ConnectionRegion.inlineMessage(for: error)
        }
    }
}

private struct SummaryView: View {
    let entries: [Entry]
    let goals: Goals
    let editGoals: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let calories = total(\.caloriesPer100g)
        let progress = NutritionProgress(value: calories, goal: goals.cal, mode: goals.goalMode)
        VStack(alignment: .leading, spacing: 18) {
            // The ring must not move to a new row when the calorie digits change.
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    calorieTotal(calories)
                    ring(progress)
                }
            } else {
                HStack(alignment: .center, spacing: 10) {
                    calorieTotal(calories)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ring(progress)
                }
            }
            Divider()
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) { macros }
            } else {
                HStack(alignment: .top, spacing: 10) { macros }
            }
            if entries.contains(where: { $0.product.hasInvalidDiaryNutrition }) {
                Text("Некорректные значения КБЖУ исключены из итогов")
                    .expFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .expCard(padding: ExpCalcStyle.diaryCardContentInset)
    }

    private func calorieTotal(_ calories: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(action: editGoals) {
                Label("Цель: \(format(goals.cal, 0)) ккал", fixedSymbol: "pencil", size: 14)
                    .expFont(.caption, weight: .medium)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    .minimumScaleFactor(0.75)
            }
            .buttonStyle(.glass)
            .tint(.primary)
            .accessibilityIdentifier("diary.calorieGoal")
            Text(format(calories, 0)).expFont(.calorieTotal, weight: .semibold)
                .monospacedDigit().tracking(-1.5).lineLimit(1).minimumScaleFactor(0.55)
            Text("из \(format(goals.cal, 0)) · осталось \(format(max(0, goals.cal - calories), 0))")
                .expFont(.footnote).foregroundStyle(.secondary)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(0.75)
        }
    }

    private func ring(_ progress: NutritionProgress) -> some View {
        ZStack {
            CalorieProgressRing(
                progress: progress,
                width: 11,
                track: .primary.opacity(0.08),
                baseStyle: ExpCalcStyle.greenGradient
            )
            Text(progress.ratio, format: .percent.precision(.fractionLength(0)))
                .expFont(.headline).monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .padding(.horizontal, 14)
        }
        .frame(width: 110, height: 110)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Дневная цель по калориям")
        .accessibilityIdentifier("diary.calorieRing")
        .accessibilityValue(progress.ratio.formatted(.percent.precision(.fractionLength(0))))
    }

    @ViewBuilder private var macros: some View {
        macro("Белки", total(\.proteinPer100g), goals.prot, ExpCalcStyle.green)
        macro("Жиры", total(\.fatPer100g), goals.fat, ExpCalcStyle.orange)
        macro("Углеводы", total(\.carbsPer100g), goals.carb, ExpCalcStyle.purple)
    }

    private func macro(_ name: String, _ value: Double, _ goal: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(name).expFont(.caption).foregroundStyle(.secondary)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    .minimumScaleFactor(0.75)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(format(value, 1))
                    .expFont(.title3, weight: .semibold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text("г").expFont(.caption).foregroundStyle(.secondary)
            }
            NutritionProgressBar(
                progress: NutritionProgress(value: value, goal: goal, mode: goals.goalMode),
                color: color, track: Color.primary.opacity(0.06), height: 6.8
            )
            Text("из \(format(goal, 0)) г").expFont(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func total(_ field: KeyPath<Product, Double?>) -> Double {
        entries.reduce(0) { $0 + ($1.product.diaryNutrient(field, grams: $1.grams) ?? 0) }
    }

    private func format(_ value: Double, _ digits: Int) -> String {
        diaryNumber(value, digits: digits...digits)
    }
}

private struct GuestDiaryTip: Tip {
    let id: String
    var title: Text { Text("Ваш дневник привязан только к этому устройству") }
    var message: Text? {
        Text("\(Text("Войдите в аккаунт").foregroundStyle(ExpCalcStyle.green).fontWeight(.semibold)), чтобы не потерять данные.")
    }
    var image: Image? { Image(systemName: "icloud") }
}

private struct GuestDiaryPrompt: View {
    let tip: GuestDiaryTip
    let login: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: login) {
                HStack(alignment: .top, spacing: 12) {
                    tip.image
                        .font(.system(size: 28))
                        .foregroundStyle(ExpCalcStyle.green)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        tip.title
                            .font(.headline)
                            .padding(.trailing, 28)
                        tip.message
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(18)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("diary.guestLogin")
            Button {
                tip.invalidate(reason: .tipClosed)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(.quaternary, in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .padding(5)
            .accessibilityLabel("Скрыть для этого дневника")
            .accessibilityIdentifier("diary.dismissGuestTip")
        }
        .buttonStyle(.plain)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
    }
}
