import SwiftUI
import UIKit

@main
struct ExpCalcApp: App {
    @UIApplicationDelegateAdaptor(ExpCalcAppDelegate.self) private var appDelegate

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
    @AppStorage(APIClient.usesProductionRoutes ? "expcalc.production.userID" : "expcalc.userID") private var userID = ""
    @AppStorage(APIClient.usesProductionRoutes ? "expcalc.production.email" : "expcalc.email") private var email = ""
    @State private var address = ""
    @State private var signingIn = false
    @State private var error: String?
    @FocusState private var emailFocused: Bool

    var body: some View {
        Group {
            if userID.isEmpty {
                loginScreen
            } else {
                TrackerView(api: APIClient(userID: userID), email: email) {
                    userID = ""
                    email = ""
                }
                .id(userID)
            }
        }
        .tint(Color(red: 0.09, green: 0.57, blue: 0.27))
        .alert("Не удалось войти", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {
            Button("ОК", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }

    private var loginScreen: some View {
        GeometryReader { geometry in
            let showsHero = geometry.size.width >= 820
            ScrollView {
                HStack(spacing: 44) {
                    if showsHero {
                        authHero
                            .frame(width: min(540, geometry.size.width * 0.46))
                    }
                    loginForm(showsMark: !showsHero)
                        .frame(maxWidth: 420)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, showsHero ? 32 : 26)
                .padding(.vertical, 28)
                .frame(minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
    }

    private func loginForm(showsMark: Bool) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            if showsMark {
                Image("ExpCalcMark")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 66, height: 66)
                    .clipShape(.rect(cornerRadius: 16))
                    .accessibilityLabel("ExpCalc")
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Добро пожаловать")
                    .expFont(.largeTitle, weight: .bold)
                    .accessibilityAddTraits(.isHeader)
                Text("Войди по электронной почте. Пароль не нужен.")
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("Электронная почта")
                    .expFont(.subheadline, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("you@example.com", text: $address)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.return)
                    .focused($emailFocused)
                    .onSubmit(signIn)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
                    .accessibilityLabel("Электронная почта")
                    .accessibilityIdentifier("login.email")

                Button(action: signIn) {
                    Group {
                        if signingIn {
                            ProgressView()
                                .accessibilityLabel("Вход в ExpCalc")
                        } else {
                            Text("Войти")
                                .fontWeight(.semibold)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(.primary)
                .controlSize(.large)
                .disabled(signingIn || !address.contains("@"))
                .accessibilityIdentifier("login.submit")
            }

            Text("При первом входе мы создадим аккаунт.")
                .expFont(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var authHero: some View {
        VStack(alignment: .leading, spacing: 28) {
            Image("ExpCalcMark")
                .resizable()
                .scaledToFit()
                .frame(width: 66, height: 66)
                .clipShape(.rect(cornerRadius: 16))
                .accessibilityLabel("ExpCalc")
            VStack(alignment: .leading, spacing: 14) {
                Text("Дневник питания\nбез рекламы")
                    .expFont(.largeTitle, weight: .bold)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Записывай приёмы пищи, следи за КБЖУ и отмечай изменения веса.")
                    .expFont(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white)
        }
        .padding(32)
        .frame(maxWidth: .infinity, minHeight: 440, alignment: .bottomLeading)
        .background(
            LinearGradient(
                colors: [Color(red: 0.05, green: 0.38, blue: 0.19), Color(red: 0.08, green: 0.50, blue: 0.25)],
                startPoint: .bottomLeading,
                endPoint: .topTrailing
            ),
            in: .rect(cornerRadius: 32)
        )
    }

    private func signIn() {
        guard !signingIn, address.contains("@") else { return }
        emailFocused = false
        signingIn = true
        Task {
            defer { signingIn = false }
            do {
                let user = try await APIClient().login(email: address.trimmingCharacters(in: .whitespacesAndNewlines))
                email = user.email
                userID = user.id
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
