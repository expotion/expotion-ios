import ExpotionDesign
import SwiftUI
import UIKit

struct TrackerView: View {
    @State var api: APIClient
    let email: String
    let onLogout: () -> Void
    var onLogin: (() -> Void)? = nil
    var isLoginPresented = false

    var body: some View {
        FeatureContainer(api: api) {
            TrackerContent(api: api, email: email, onLogout: onLogout, onLogin: onLogin,
                           isLoginPresented: isLoginPresented)
        }
    }
}

private struct TrackerContent: View {
    let api: APIClient
    let email: String
    let onLogout: () -> Void
    let onLogin: (() -> Void)?
    let isLoginPresented: Bool

    @State private var onboardingKey: String?
    // A one-launch preview never resets the account's existing goals or dismissal flag.
    @MainActor private static var previewRequested = ProcessInfo.processInfo.arguments.contains("-expotionPreviewWelcome")
    @State private var previewingWelcome = false
    #if DEBUG
    @MainActor private static var forceGoalSetup = ProcessInfo.processInfo.arguments.contains("-expcalcGoalSetupTest")
    #endif

    @Environment(\.featureAccess) private var features
    @Environment(\.expUsesLargeLayout) private var large
    @State private var composerHeight: CGFloat = 0
    private var isProMode: Bool { features.expert && features.fullAccess }
    private var usesQuickMenu: Bool { features.usesQuickMenu }
    private var visibleTabs: [TrackerTab] { TrackerTab.allCases.filter { $0.isVisible(in: features) } }

    @AppStorage("expcalc.nutritionActivity.enabled") private var showsNutritionActivity = false
    @State private var nutritionSurfaces = NutritionSurfaces()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(NutritionShortcutRouter.self) private var shortcuts
    @State private var deletionUndo = RecordDeletionUndo()

    @State private var navigation = TrackerCoordinator()
    @State private var model = TrackerDayModel()
    @State private var logout = TrackerLogout()

    private struct ActivityWatch: Equatable {
        let id: String?
        let active: Bool
        let automatic: Bool
    }

    private struct SurfaceRequest: Equatable {
        let revision: Int
        let goals: Int
        let surfaces: Int
        let phase: ScenePhase
        let activityRevision: Int
        let liveEnabled: Bool
        let features: FeatureAccess
    }

    private var surfaceRequest: SurfaceRequest {
        SurfaceRequest(revision: model.revision, goals: model.goalsRevision, surfaces: model.surfaceRevision,
                       phase: scenePhase, activityRevision: nutritionSurfaces.activityRevision,
                       liveEnabled: showsNutritionActivity && features.fullAccess, features: features)
    }

    var body: some View {
        ZStack {
            mainScreen
                .ignoresSafeArea(.keyboard, edges: navigation.search != nil ? .bottom : [])
                .opacity(navigation.search != nil && !navigation.isEntryScannerVisible ? 0 : 1)
                .accessibilityHidden(navigation.search != nil)
                .allowsHitTesting(navigation.search == nil)

            if let search = navigation.search {
                AddFoodView(
                    api: api,
                    day: DiaryDay.key(model.day),
                    initialMeal: search.meal,
                    opensScanner: search.entryPoint == .barcode,
                    trackerSearch: TrackerSearchContext(close: navigation.closeSearch, opensMenu: search.entryPoint == .menu),
                    diarySnapshot: search.snapshot,
                    focusesSearchOnEntry: search.entryPoint != .menu,
                    onScannerVisibility: { navigation.isEntryScannerVisible = $0 },
                    onSaved: refresh
                )
                .id(search.shortcutID)
                .recordDeletionUndoBanner(bottomPadding: composerInset)
                .background {
                    if !navigation.isEntryScannerVisible { ExpCalcStyle.canvas.ignoresSafeArea() }
                }
                .transition(search.entryPoint == .barcode ? .opacity : .identity)
            }
        }
        .background(ExpCalcStyle.canvas.ignoresSafeArea())
        .task(id: "\(model.selectedDay):\(model.goalsRevision):\(scenePhase)") {
            if scenePhase == .active { await model.loadGoals(from: api.goalsRepository) }
        }
        .task(id: ActivityWatch(id: nutritionSurfaces.activityID, active: scenePhase == .active,
                                automatic: surfaceRequest.liveEnabled)) {
            guard scenePhase == .active, let id = nutritionSurfaces.activityID else { return }
            await nutritionSurfaces.observeActivity(id: id, automatic: surfaceRequest.liveEnabled)
        }
        .task(id: surfaceRequest) {
            if scenePhase == .active && !logout.signingOut {
                await nutritionSurfaces.refresh(api: api, liveEnabled: surfaceRequest.liveEnabled,
                                                isProMode: isProMode, revision: model.revision, features: features)
            }
        }
        .alert(L("Остались несохранённые изменения"), isPresented: $logout.pendingLogout) {
            Button(L("Понятно"), role: .cancel) {}
        } message: {
            Text(L("Дождитесь синхронизации дневника перед выходом."))
        }
        .onReceive(NotificationCenter.default.publisher(for: .watchMealChanged)) { event in
            guard event.object as? String == api.cacheEnvironment + "." + (api.userID ?? "guest"),
                  !logout.signingOut else { return }
            model.recordsChanged()
        }
        .onReceive(NotificationCenter.default.publisher(for: .foodProductUpdated)) { event in
            guard event.object as? DiaryCache === api.diary, !logout.signingOut else { return }
            model.recordsChanged()
        }
        .onReceive(NotificationCenter.default.publisher(for: .offlineSyncFinished)) { _ in
            guard !logout.signingOut else { return }
            // Refresh snapshots without dismissing an open editor.
            model.syncFinished()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            model.refreshDate()
            model.refreshSurfaces()
        }
        .onChange(of: features) { _, current in
            navigation.reconcile(features: current)
        }
        .onChange(of: shortcuts.pending, initial: true) { _, _ in openPendingShortcut() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { model.refreshDate() }
            openPendingShortcut()
        }
        .task(id: canOfferGoalSetup) {
            guard canOfferGoalSetup else { return }
            // Let tab, login and shortcut transitions finish before presenting.
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            offerGoalSetup()
        }
        .sheet(isPresented: $navigation.isGoalsEditorOpen, onDismiss: {
            if let onboardingKey {
                UserDefaults.standard.set(true, forKey: onboardingKey)
                self.onboardingKey = nil
            }
            previewingWelcome = false
            showPendingPresentation()
        }) {
            goalsEditor
        }
        .sheet(isPresented: Binding(
            get: { navigation.sheet != nil },
            set: { if !$0 { navigation.sheet = nil } }
        ), onDismiss: showPendingPresentation) {
            if let route = navigation.sheet {
                Group {
                    if case .voice = route {
                        popup(route)
                    } else {
                        popup(route).presentationDetents(large ? [.large] : route.detents(expert: isProMode))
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
        TabView(selection: Binding<TrackerTab>(
            get: { navigation.activeTab.isVisible(in: features) ? navigation.activeTab : .diary },
            set: { navigation.activeTab = $0 }
        )) {
            Tab(TrackerTab.diary.title, systemImage: TrackerTab.diary.icon, value: .diary) {
                JournalView(
                    api: api, day: $model.day, isWaterDetailOpen: $navigation.isWaterDetailOpen, showCalendar: $navigation.isDiaryCalendarOpen,
                    goals: model.dailyGoals,
                    goalsError: model.goalsError, retryGoals: retryGoals,
                    revision: model.revision, goalsRevision: model.goalsRevision,
                    addMeal: { meal, entries in
                        navigation.openSearch(.init(
                            meal: meal,
                            snapshot: FoodDiarySnapshot(entries: entries, goals: model.dailyGoals)
                        ))
                    }, editGoals: { navigation.isGoalsEditorOpen = true },
                    edit: { navigation.sheet = .edit($0) },
                    onMealsChanged: { model.recordsChanged() },
                    onWaterChanged: { nutritionSurfaces.refreshWater(userID: api.userID) },
                    onSheetDismissed: showPendingPresentation,
                    onLogin: onLogin,
                    bottomInset: contentInset,
                    header: { if usesQuickMenu { tabControl } }
                )
                .recordDeletionUndoBanner(bottomPadding: undoBottomPadding, isEnabled: !navigation.isWaterDetailOpen)
                .toolbar(tabBarVisibility, for: .tabBar)
            }
            if visibleTabs.contains(.dashboard) {
                Tab(TrackerTab.dashboard.title, systemImage: TrackerTab.dashboard.icon, value: .dashboard) {
                    DashboardView(api: api, revision: model.revision, isProMode: isProMode, back: { navigation.activeTab = .diary }, addWeight: { navigation.sheet = .weight($0 ?? model.day) }, onWeightChanged: { model.recordsChanged() }, bottomInset: contentInset) {
                        if usesQuickMenu { tabControl }
                    }
                    .recordDeletionUndoBanner(bottomPadding: undoBottomPadding)
                    .toolbar(tabBarVisibility, for: .tabBar)
                }
            }
            if visibleTabs.contains(.routine) {
                Tab(TrackerTab.routine.title, systemImage: TrackerTab.routine.icon, value: .routine) {
                    RoutineView(api: api.routineRepository, createOnEntry: $navigation.createRoutineOnEntry, onMutation: { model.refreshSurfaces() }) {
                        if usesQuickMenu { tabControl }
                    }
                    .id(navigation.routineShortcutID)
                    .toolbar(tabBarVisibility, for: .tabBar)
                }
            }
            Tab(TrackerTab.profile.title, systemImage: TrackerTab.profile.icon, value: .profile) {
                TrackerProfile(
                    api: api, email: email, profilePath: $navigation.profilePath, isProMode: usesQuickMenu,
                    showsNutritionActivity: $showsNutritionActivity, nutritionSurfaces: nutritionSurfaces,
                    contentInset: contentInset, canEditGoals: model.currentGoals != nil, goalsError: model.goalsError,
                    editGoals: { navigation.isGoalsEditorOpen = true }, retryGoals: retryGoals,
                    signOut: signOut, onLogin: onLogin
                ) { tabControl }
                    .recordDeletionUndoBanner(bottomPadding: undoBottomPadding)
                    .toolbar(navigation.profilePath.isEmpty ? tabBarVisibility : .hidden, for: .tabBar)
            }
        }
        .tint(ExpCalcStyle.green)
        .overlay(alignment: .bottom) {
            if usesQuickMenu && navigation.showsComposer {
                TrackerComposer(isSearchShortcut: true, select: { navigation.selectAction($0, day: model.day, features: features) }) {
                    Button { navigation.openSearch() } label: {
                        ViewThatFits(in: .horizontal) {
                            if !large {
                                Text(L("Поиск продукта")).fixedSize()
                            }
                            Text(L("Поиск"))
                        }
                            .expFont(.body)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: ExpCalcStyle.searchControlSize, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Поиск продукта"))
                    .accessibilityIdentifier("tracker.search")
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: {
                    composerHeight = $0
                }
            }
        }
    }

    private var tabBarVisibility: Visibility { usesQuickMenu ? .hidden : .visible }
    // At large sizes the quick actions can move to a second line.
    private var composerInset: CGFloat {
        max(ExpCalcStyle.composerScrollInset, composerHeight + 8)
    }
    private var undoBottomPadding: CGFloat { usesQuickMenu ? composerInset : 8 }
    private var contentInset: CGFloat { usesQuickMenu ? composerInset : 0 }

    private var tabControl: some View {
        HStack(spacing: 2) {
            ForEach(visibleTabs, id: \.self) { tab in
                let isSelected = navigation.activeTab == tab
                Button {
                    navigation.activeTab = tab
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
                .accessibilityShowsLargeContentViewer {
                    Label(tab.title, systemImage: tab.icon)
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("tracker.tab.\(tab.rawValue)")
            }
        }
        .padding(4)
        .glassEffect(.regular, in: .capsule)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
    }

    private func openPendingShortcut() {
        guard scenePhase == .active, let request = shortcuts.takePendingRequest() else { return }
        if !Calendar.current.isDateInToday(model.day) { model.day = .now }
        navigation.open(request, features: features)
    }

    private func showPendingPresentation() {
        navigation.resumeAfterDismissal(features: features)
    }

    private var canOfferGoalSetup: Bool {
        (model.needsGoalSetup || (Self.previewRequested && model.currentGoals != nil)) &&
            !previewingWelcome && onboardingKey == nil && scenePhase == .active &&
            !isLoginPresented && !logout.signingOut && !logout.pendingLogout &&
            shortcuts.pending == nil && navigation.canPresentGoalSetup
    }

    private func offerGoalSetup() {
        guard canOfferGoalSetup, let userID = api.userID else { return }
        if Self.previewRequested {
            Self.previewRequested = false
            previewingWelcome = true
            navigation.isGoalsEditorOpen = true
            return
        }
        let key = "expcalc.goalSetup.dismissed.\(api.cacheEnvironment).\(userID)"
        let dismissed = UserDefaults.standard.bool(forKey: key)
        #if DEBUG
        guard Self.forceGoalSetup || !dismissed else { return }
        Self.forceGoalSetup = false
        #else
        guard !dismissed else { return }
        #endif
        onboardingKey = key
        navigation.isGoalsEditorOpen = true
    }

    private func retryGoals() {
        Task { await model.loadGoals(from: api.goalsRepository) }
    }

    private func refresh() {
        navigation.sheet = nil
        model.recordsChanged()
    }

    private func signOut() {
        logout.start(api: api, disableActivity: { showsNutritionActivity = false }) {
            nutritionSurfaces.signOut()
            onLogout()
        }
    }

    @ViewBuilder
    private func popup(_ route: TrackerSheet) -> some View {
        switch route {
        case .portion(let product):
            AddFoodView(api: api, day: DiaryDay.key(model.day), initialProduct: product, onSaved: refresh)
        case .edit(let entry):
            EditFoodEntryView(api: api, entry: entry, onSaved: refresh, onDeleted: { model.recordsChanged() })
        case .product:
            ProductCreationSheet(api: api, day: model.selectedDay, onPortionSaved: refresh) { product in
                AddFoodView(api: api, day: DiaryDay.key(model.day), initialProduct: product, onSaved: refresh)
            }
        case .weight(let measurementDay):
            WeightEditorView(api: api, day: measurementDay, onSaved: refresh)
        case .voice:
            VoiceMealEditorView(api: api, day: DiaryDay.key(model.day), onSaved: refresh)
        case .recipe:
            RecipeEditorView(api: api, day: DiaryDay.key(model.day)) { navigation.sheet = .portion($0) }
        }
    }

    @ViewBuilder private var goalsEditor: some View {
        if let current = model.currentGoals {
            GoalsEditorView(api: api, goals: current, onboarding: previewingWelcome || onboardingKey != nil) { updated in
                model.apply(updated)
                navigation.isGoalsEditorOpen = false
            }
        }
    }
}
