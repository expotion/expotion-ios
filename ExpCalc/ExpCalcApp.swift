import TipKit
import SwiftUI
import UIKit

@main
struct ExpCalcApp: App {
    @UIApplicationDelegateAdaptor(ExpCalcAppDelegate.self) private var appDelegate

    init() {
        try? Tips.configure()
    }

    var body: some Scene {
        WindowGroup {
            ExpCalcRootView()
                .environment(NutritionShortcutRouter.shared)

        }
    }
}

@MainActor
@Observable
final class NutritionShortcutRouter {
    struct Request: Equatable {
        let shortcut: NutritionShortcut
        let id = UUID()
    }

    static let shared = NutritionShortcutRouter()
    private(set) var pending: Request?

    func open(_ shortcut: NutritionShortcut) {
        pending = Request(shortcut: shortcut)
    }

    @discardableResult
    func open(_ item: UIApplicationShortcutItem) -> Bool {
        switch item.type {
        case "ru.expcalc.meal": open(.meal)
        case "ru.expcalc.barcode": open(.barcode)
        default: return false
        }
        return true
    }

    func takePendingRequest() -> Request? {
        let request = pending
        pending = nil
        return request
    }
}

final class ExpCalcAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        HomeActionsHandler.registerRoutineSync()
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        if session.role == .windowApplication { configuration.delegateClass = ExpCalcSceneDelegate.self }
        return configuration
    }
}

final class ExpCalcSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let shortcutItem = options.shortcutItem, NutritionShortcutRouter.shared.open(shortcutItem) { return }
        self.scene(scene, openURLContexts: options.urlContexts)
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        guard let shortcut = contexts.compactMap({ NutritionShortcut(url: $0.url) }).first else { return }
        NutritionShortcutRouter.shared.open(shortcut)
    }

    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem
    ) async -> Bool {
        NutritionShortcutRouter.shared.open(shortcutItem)
    }
}

private struct ExpCalcRootView: View {
    var body: some View {
        Group {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-expcalcSmokeTest") {
                TrackerView(api: SimulatorFixtures.api, email: "qa@example.invalid", onLogout: {})
                    .tint(Color(red: 0.09, green: 0.57, blue: 0.27))
            } else {
                SessionView()
            }
            #else
            SessionView()
            #endif
        }
        .expFont(.body)
    }
}

private struct SessionView: View {
    @State private var session: DiarySession = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-guestLoginFixture") || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            let suite = UserDefaults.standard.string(forKey: "guestLoginSuite").flatMap(UUID.init(uuidString:))?.uuidString ?? UUID().uuidString
            return DiarySession(api: SimulatorFixtures.api, defaults: UserDefaults(suiteName: suite)!)
        }
        #endif
        return DiarySession()
    }()
    @State private var login = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if let api = session.current {
                TrackerView(api: api, email: session.account?.email ?? "",
                            onLogout: { session.logout() },
                            onLogin: session.account == nil ? { login = true } : nil)
                    .id(session.revision)
            } else if session.recovery && session.failure == nil {
                VStack(spacing: 16) {
                    Text("Чтобы восстановить доступ к дневнику, подтвердите почту.")
                    ExpPrimaryButton(title: "Войти") { login = true }
                    if session.canRetryGuest {
                        Button("Повторить загрузку дневника") { Task { await session.start() } }
                    } else {
                        Button("Выйти из аккаунта", role: .destructive) {
                            NutritionSurfaces().signOut()
                            session.logout()
                        }
                    }
                }.padding(24)
            } else if let failure = session.failure {
                VStack(spacing: 16) {
                    Text(failure)
                    Button("Повторить") { Task { await session.start() } }
                }.padding(24)
            } else {
                ProgressView()
            }
        }
        .task {
            await session.start()
            if session.pendingLogin != nil && (session.account == nil || session.recovery) {
                login = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .connectionRestored)) { _ in
            Task {
                if let api = session.current {
                    if await OfflineStore.shared.pendingCount(api: api) == 0 {
                        NotificationCenter.default.post(name: .offlineSyncFinished, object: nil)
                    } else {
                        await OfflineStore.shared.sync(api: api)
                    }
                } else if session.failure != nil { await session.start() }
            }
        }
        .task(id: "\(phase)-\(session.revision)") {
            guard phase == .active else { return }
            while !Task.isCancelled {
                if ConnectionPresenter.shared.isOffline {
                    let origins = APIClient.usesProductionRoutes ? APIRoutes.productionOrigins : [APIClient.development]
                    if await ConnectionCheck.waitForRecovery(origins: origins, timeout: .seconds(4)),
                       !Task.isCancelled {
                        if APIClient.usesProductionRoutes { await APIRoutes.production.networkChanged() }
                        ConnectionPresenter.shared.restored()
                    }
                } else if let api = session.current, api.managedConnection {
                    await OfflineStore.shared.sync(api: api)
                }
                do { try await Task.sleep(for: .seconds(15)) } catch { break }
            }
        }
        .sheet(isPresented: $login, onDismiss: session.cancelLogin) {
            EmailLoginSheet(request: session.request, verify: session.verify, initialEmail: session.loginEmail,
                            pending: session.pendingLogin, cancelPending: session.cancelLogin)
        }
    }
}
