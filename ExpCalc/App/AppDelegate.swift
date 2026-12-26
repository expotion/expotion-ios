import UIKit

final class ExpCalcAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        HomeActionsHandler.registerRoutineSync()
        WatchVoiceInbox.shared.activate()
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
    private var keyboardDismissal: KeyboardDismissal?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-expotionBoldTextFixture"),
           arguments.contains("-expcalcSmokeTest") || arguments.contains("-guestLoginFixture") {
            (scene as? UIWindowScene)?.traitOverrides.legibilityWeight = .bold
        }
        #endif
        keyboardDismissal = KeyboardDismissal(scene: scene)
        if let shortcutItem = options.shortcutItem, NutritionShortcutRouter.shared.open(shortcutItem) { return }
        self.scene(scene, openURLContexts: options.urlContexts)
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        if contexts.contains(where: { TelegramLogin.shared.open($0.url) }) { return }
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
