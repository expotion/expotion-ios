import ExpotionDesign
import SwiftUI
import UIKit

struct TrackerProfile<Header: View>: View {
    let api: APIClient
    let email: String
    @Binding var profilePath: [ProfileRoute]
    let isProMode: Bool
    @Binding var showsNutritionActivity: Bool
    let nutritionSurfaces: NutritionSurfaces
    let contentInset: CGFloat
    let canEditGoals: Bool
    let goalsError: String?
    let editGoals: () -> Void
    let retryGoals: () -> Void
    let signOut: () -> Void
    let onLogin: (() -> Void)?
    @ViewBuilder let header: () -> Header
    @Environment(AccountSettings.self) private var account
    @Environment(\.featureAccess) private var features
    @State private var support = false
    @Environment(RecordDeletionUndo.self) private var deletionUndo

    var body: some View {
        NavigationStack(path: $profilePath) {
            profile
                .navigationTitle("Профиль")
                .toolbar(isProMode ? .hidden : .visible, for: .navigationBar)
                .navigationDestination(for: ProfileRoute.self) { route in
                    switch route {
                    case .account:
                        if onLogin == nil {
                            ProfileAccountView(icon: TrackerProfileAssets.appIcon, email: email, onLogout: signOut, surfaces: nutritionSurfaces)
                        }
                    case .proSettings:
                        TrackerProSettings(activityEnabled: showsNutritionActivity || nutritionSurfaces.activityID != nil)
                    case .consents:
                        ConsentSettings()
                    case .cache:
                        CacheSettings(api: api)
                    case .activitySettings:
                        TrackerActivitySettings(
                            isEnabled: Binding(
                                get: { showsNutritionActivity },
                                set: { enabled in
                                    nutritionSurfaces.setAutomatic(enabled)
                                    showsNutritionActivity = enabled
                                }
                            ),
                            showsRoutine: features.routine,
                            surfaces: nutritionSurfaces
                        )
                    }
                }
        }
        .sheet(isPresented: $support) { SupportChatView(accountID: account.scope) }
        .alert("Не удалось сохранить", isPresented: Binding(
            get: { account.error != nil }, set: { if !$0 { account.error = nil } }
        )) {
            Button("ОК", role: .cancel) {}
        } message: { Text(account.error ?? "") }
    }

    private var profile: some View {
        List {
            if isProMode {
                header()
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
                        ProfileIdentityRow(icon: TrackerProfileAssets.appIcon, email: email)
                    }
                    .accessibilityIdentifier("profile.account")
                }
            }

            MembershipSection(dismissible: true)
            Section {
                Button(action: editGoals) {
                    ProfileSettingRow(title: "Цели", icon: "target", color: ExpCalcStyle.green, showsChevron: true)
                }
                .buttonStyle(.plain)
                .disabled(!canEditGoals)
                if let goalsError {
                    Button(action: retryGoals) {
                        ProfileSettingRow(title: "Повторить загрузку целей", icon: "arrow.clockwise", color: .blue)
                    }
                    .buttonStyle(.plain)
                    Text(goalsError).expFont(.footnote).foregroundStyle(.secondary)
                }
            }
            Section {
                NavigationLink(value: ProfileRoute.proSettings) {
                    ProfileSettingRow(title: "Функции", icon: "slider.horizontal.3", color: .blue)
                }
                .accessibilityIdentifier("profile.proSettings")
                NavigationLink(value: ProfileRoute.cache) {
                    ProfileSettingRow(title: "Использование памяти", icon: "internaldrive.fill", color: .indigo)
                }
                .accessibilityIdentifier("profile.cache")
            }
            Section {
                Button { support = true } label: {
                    ProfileSettingRow(title: "Техподдержка", icon: "bubble.left.and.bubble.right.fill",
                                      color: .purple, showsChevron: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("profile.support")
                NavigationLink(value: ProfileRoute.consents) {
                    ProfileSettingRow(title: "Документы и согласия", icon: "hand.raised.fill", color: .teal)
                }
                .accessibilityIdentifier("profile.consents")
            }
            if onLogin == nil {
                Section {
                    Button(role: .destructive, action: signOut) {
                        ProfileSettingRow(title: "Выйти", icon: "rectangle.portrait.and.arrow.right", color: .red)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("profile.logout")
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(16)
        .contentMargins(.bottom, contentInset, for: .scrollContent)
        .contentMargins(.top, 0, for: .scrollContent)
    }

}

private struct ProfileIdentityRow: View {
    let icon: Image
    let email: String
    @Environment(AccountSettings.self) private var account

    var body: some View {
        HStack(spacing: 12) {
            icon.resizable().scaledToFit().frame(width: 48, height: 48)
                .clipShape(.rect(cornerRadius: 12)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(account.nickname).expFont(.headline)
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
    let onLogout: (() -> Void)?
    let surfaces: NutritionSurfaces
    @Environment(AccountSettings.self) private var account
    @Environment(\.deleteCurrentAccount) private var deleteCurrentAccount
    @State private var confirmingDeletion = false
    private var deleting: Bool { account.deleting }
    @State private var failure: String?
    @State private var editing = false
    @State private var draft = ""

    private var name: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        List {
            Section {
                ProfileIdentityRow(icon: icon, email: email)
                Button {
                    draft = account.nickname
                    editing = true
                } label: {
                    ProfileSettingRow(title: "Изменить никнейм", icon: "pencil", color: .blue)
                }
                .tint(ExpCalcStyle.green)
                .accessibilityIdentifier("account.nickname")
                .disabled(account.saving || account.info == nil)
                if account.unavailable {
                    Button("Повторить загрузку профиля") { Task { await account.refresh() } }
                }
            }
            if let onLogout {
                Section {
                    Button(role: .destructive, action: onLogout) {
                        ProfileSettingRow(title: "Выйти из аккаунта", icon: "rectangle.portrait.and.arrow.right", color: .red)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("account.logout")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Аккаунт")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .navigationBarBackButtonHidden(deleting)
        .safeAreaInset(edge: .bottom) {
            if deleting {
                ProgressView("Удаляем аккаунт…").padding()
            } else {
                Button("Удалить аккаунт", role: .destructive) { confirmingDeletion = true }
                    .buttonStyle(.borderless)
                    .tint(.red)
                    .frame(minHeight: 44)
                    .padding(.bottom, 12)
                    .accessibilityIdentifier("profile.deleteAccount")
            }
        }
        .disabled(deleting || account.saving)
        .alert("Никнейм", isPresented: $editing) {
            TextField("Никнейм", text: $draft).autocorrectionDisabled()
            Button("Сохранить") {
                let value = name
                editing = false
                Task { await account.save(.name(value)) }
            }.disabled(name.isEmpty || name.count > 40 || name == account.nickname)
            Button("Отмена", role: .cancel) {}
        } message: { Text("От 1 до 40 символов.") }
        .alert("Удалить аккаунт?", isPresented: $confirmingDeletion) {
            Button("Удалить аккаунт", role: .destructive) {
                guard !deleting else { return }
                account.beginDeletion()
                Task {
                    do {
                        try await deleteCurrentAccount()
                        surfaces.signOut()
                    } catch {
                        account.deleting = false
                        failure = ConnectionRegion.inlineMessage(for: error)
                    }
                }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Аккаунт, дневник, история веса и несинхронизированные записи будут удалены без возможности восстановления.")
        }
        .alert("Не удалось удалить аккаунт", isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) {
            Button("ОК", role: .cancel) {}
        } message: { Text(failure ?? "") }
    }
}

private struct ConsentSettings: View {
    @Environment(AccountSettings.self) private var account
    @State private var revoking: AccountChange?

    private var showsAnalytics: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-featureFixture") { return true }
        #endif
        return APIClient.usesProductionRoutes
    }

    var body: some View {
        List {
            Section {
                document(.terms, title: "Пользовательское соглашение", icon: "doc.text.fill", color: .blue)
                document(.privacy, title: "Политика конфиденциальности", icon: "lock.fill", color: .indigo)
                document(.consent, title: "Согласие на обработку персональных данных", icon: "hand.raised.fill", color: .teal)
            } header: { Text("Документы").font(.subheadline) }
            Section {
                if let info = account.info {
                    consent("Принимаю условия соглашения", "terms", info.termsAccepted, .terms(!info.termsAccepted))
                    consent("Разрешаю обработку персональных данных", "personalData", info.personalDataAccepted, .processing(!info.personalDataAccepted))
                } else if !account.unavailable {
                    ProgressView()
                }
                if account.unavailable {
                    Button("Повторить загрузку") { Task { await account.refresh() } }
                }
            } header: { Text("Мои согласия").font(.subheadline) }
            footer: {
                Text("После отзыва согласия мы запросим его снова при следующем входе.")
                    .font(.footnote)
            }
            Section {
                Toggle("Обработка с помощью ИИ", isOn: Binding(
                    get: { account.aiSharingAllowed }, set: { account.setAISharing($0) }
                ))
                .accessibilityIdentifier("consent.ai")
            } footer: {
                Text(AccountSettings.aiDisclosure).font(.footnote)
            }
            if showsAnalytics, account.info?.personalDataAccepted == true || account.analyticsEnabled {
                Section {
                    Toggle("Аналитика приложения", isOn: Binding(
                        get: { account.analyticsEnabled }, set: { account.setAnalytics($0) }
                    ))
                } footer: {
                    Text("Яндекс AppMetrica получает технические данные устройства, статистику сеансов и способ ввода еды. Дневник и записи голоса не передаются.")
                        .font(.footnote)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(16)
        .tint(ExpCalcStyle.green)
        .navigationTitle("Документы и согласия")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .alert("Отозвать согласие?", isPresented: Binding(
            get: { revoking != nil }, set: { if !$0 { revoking = nil } }
        ), presenting: revoking) { change in
            Button("Отозвать", role: .destructive) { Task { await account.save(change) } }
            Button("Отмена", role: .cancel) {}
        } message: { _ in Text("Записи дневника сохранятся. При следующем входе приложение снова запросит согласие.") }
    }

    private func document(_ page: LegalDocument, title: String, icon: String, color: Color) -> some View {
        Link(destination: page.url) {
            ProfileSettingRow(title: title, icon: icon, color: color, external: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("document." + page.rawValue)
    }

    private func consent(_ title: String, _ id: String, _ accepted: Bool, _ change: AccountChange) -> some View {
        Toggle(isOn: Binding(get: { accepted }, set: { value in
            if value { Task { await account.save(change) } }
            else { revoking = change }
        })) {
            Text(title).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("consent." + id)
        .disabled(account.saving)
    }
}

struct ProfileSettingRow: View {
    let title: String
    let icon: String
    let color: Color
    var showsChevron = false
    var external = false
    var status: String? = nil

    var body: some View {
        HStack(spacing: 13) {
            SettingIcon(symbol: icon, color: color)
            Text(title)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let status { Text(status).foregroundStyle(.secondary) }
            if external {
                ExpSymbol("arrow.up.right", size: 14, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            } else if showsChevron {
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

@MainActor
private enum TrackerProfileAssets {
    static let appIcon: Image = {
        let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any]
        let primaryIcon = icons?["CFBundlePrimaryIcon"] as? [String: Any]
        let iconFiles = primaryIcon?["CFBundleIconFiles"] as? [String]
        if let iconName = iconFiles?.last, let icon = UIImage(named: iconName) {
            return Image(uiImage: icon)
        }
        return Image("ExpCalcMark")
    }()
}
