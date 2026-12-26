import ExpotionDesign
import TipKit
import SwiftUI
import UIKit

struct DeleteCurrentAccount: Sendable, Equatable {
    let session: DiarySession?
    let revision: UUID?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.session === rhs.session && lhs.revision == rhs.revision
    }

    @MainActor func callAsFunction() async throws {
        guard let session, let revision else { throw APIError.invalidRequest }
        try await session.deleteAccount(expectedRevision: revision)
    }
}

extension EnvironmentValues {
    @Entry var deleteCurrentAccount = DeleteCurrentAccount(session: nil, revision: nil)
}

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
                .modifier(StartupBannerModifier())

        }
    }
}

private struct ExpCalcRootView: View {
    @State private var windowWidth: CGFloat = .infinity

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
        .environment(\.expWindowWidth, windowWidth)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { windowWidth = $0 }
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
    @State private var ready = false
    @Environment(\.scenePhase) private var phase

    private func recoveryActions(@ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            VStack(spacing: 16, content: content)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
                .padding(24)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
    }

    var body: some View {
        Group {
            if let api = session.current {
                TrackerView(api: api, email: session.account?.email ?? "",
                            onLogout: { session.logout() },
                            onLogin: session.account == nil ? { login = true } : nil,
                            isLoginPresented: login)
                    .environment(\.deleteCurrentAccount, DeleteCurrentAccount(session: session, revision: session.revision))
                    .id(session.revision)
            } else if session.recovery && session.failure == nil {
                recoveryActions {
                    Text(L("Чтобы восстановить доступ к дневнику, подтвердите почту."))
                    ExpPrimaryButton(title: L("Войти"), titleWeight: .medium) { login = true }
                    if session.canRetryGuest {
                        Button(L("Повторить загрузку дневника")) { Task { await session.start() } }
                    } else {
                        Button(L("Выйти из аккаунта"), role: .destructive) {
                            NutritionSurfaces().signOut()
                            session.logout()
                        }
                    }
                }
            } else if let failure = session.failure, !ConnectionPresenter.shared.checkingSilently {
                recoveryActions {
                    Text(failure)
                    Button(L("Повторить")) { Task { await session.start() } }
                }
            } else {
                ProgressView()
            }
        }
        .task { [session] in
            ConnectionPresenter.shared.verifyRecovery = { [weak session] reads in
                guard let session else { return false }
                guard await session.resumeAfterConnectionFailure() else { return false }
                guard let api = session.current else { return session.recovery }
                let currentReads = reads.values.filter { $0.owner == api.userID }.map(\.request)
                return await api.canResume(currentReads)
            }
            await session.start()
            ready = true
            if session.pendingLogin != nil && (session.account == nil || session.recovery) {
                login = true
            }
        }
        .disabled(session.telegramBusy)
        .overlay { if session.telegramBusy { ProgressView().padding().background(.regularMaterial, in: Capsule()) } }
        .onChange(of: ready && TelegramLogin.shared.code != nil, initial: true) { _, available in
            guard available, let code = TelegramLogin.shared.take() else { return }
            Task { await session.verifyTelegram(code) }
        }
        .alert("Telegram", isPresented: Binding(get: { session.telegramNotice != nil }, set: {
            if !$0 { session.telegramNotice = nil }
        })) {
            if session.telegramEmailRequired {
                Button(L("Войти по почте")) { login = true }
            }
            Button(L("Закрыть"), role: .cancel) { session.dismissTelegramRecovery() }
        } message: { Text(session.telegramNotice ?? "") }
        .onReceive(NotificationCenter.default.publisher(for: .connectionRestored)) { _ in
            Task { await SessionSync.connectionRestored(session) }
        }
        .task(id: "\(phase)-\(session.revision)") {
            guard phase == .active else { return }
            await SessionSync.runWhileActive(session)
        }
        .sheet(isPresented: $login, onDismiss: { session.dismissTelegramRecovery(); session.cancelLogin() }) {
            EmailLoginSheet(lookup: session.requiredConsents, request: session.request, verify: session.verify, initialEmail: session.loginEmail,
                            pending: session.pendingLogin, cancelPending: session.cancelLogin)
        }
    }
}
