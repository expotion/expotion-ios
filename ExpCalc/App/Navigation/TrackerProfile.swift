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
    @Environment(\.openURL) private var openURL
    @State private var support = false
    @Environment(\.expUsesLargeLayout) private var large
    @Environment(RecordDeletionUndo.self) private var deletionUndo

    var body: some View {
        NavigationStack(path: $profilePath) {
            profile
                .navigationTitle(L("Профиль"))
                .toolbar(isProMode || large ? .hidden : .visible, for: .navigationBar)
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
        .alert(L("Не удалось сохранить"), isPresented: Binding(
            get: { account.error != nil }, set: { if !$0 { account.error = nil } }
        )) {
            Button(L("ОК"), role: .cancel) {}
        } message: { Text(account.error ?? "") }
    }

    private var profile: some View {
        List {
            if large && !isProMode {
                Text(L("Профиль"))
                    .expFont(.title2, weight: .bold)
                    .accessibilityAddTraits(.isHeader)
                    .listRowInsets(.init())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if isProMode {
                header()
                    .listRowInsets(.init())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Section {
                if let onLogin {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L("Войдите, чтобы сохранить данные"))
                            .expFont(.headline, weight: .medium)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        ExpPrimaryButton(title: L("Войти"), titleWeight: .medium) {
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
                    ProfileSettingRow(title: L("Цели"), icon: "target", color: ExpCalcStyle.green, showsChevron: true)
                }
                .buttonStyle(.plain)
                .disabled(!canEditGoals)
                if let goalsError {
                    Button(action: retryGoals) {
                        ProfileSettingRow(title: L("Повторить загрузку целей"), icon: "arrow.clockwise", color: .blue)
                    }
                    .buttonStyle(.plain)
                    Text(goalsError).expFont(.footnote).foregroundStyle(.secondary)
                }
            }
            Section {
                NavigationLink(value: ProfileRoute.proSettings) {
                    ProfileSettingRow(title: L("Функции"), icon: "slider.horizontal.3", color: .blue)
                }
                .accessibilityIdentifier("profile.proSettings")
                NavigationLink(value: ProfileRoute.cache) {
                    ProfileSettingRow(title: L("Использование памяти"), icon: "internaldrive.fill", color: .indigo)
                }
                .accessibilityIdentifier("profile.cache")
                Button {
                    if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
                } label: {
                    ProfileSettingRow(title: L("Язык"), icon: "globe", color: .blue, external: true,
                                      status: appUsesEnglish ? "English" : "Русский")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("profile.language")
            }
            Section {
                Button { support = true } label: {
                    ProfileSettingRow(title: L("Техподдержка"), icon: "bubble.left.and.bubble.right.fill",
                                      color: .purple, showsChevron: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("profile.support")
                NavigationLink(value: ProfileRoute.consents) {
                    ProfileSettingRow(title: L("Документы и согласия"), icon: "hand.raised.fill", color: .teal)
                }
                .accessibilityIdentifier("profile.consents")
            }
            if onLogin == nil {
                Section {
                    Button(role: .destructive, action: signOut) {
                        ProfileSettingRow(title: L("Выйти"), icon: "rectangle.portrait.and.arrow.right", color: .red)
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

    @Environment(\.expUsesLargeLayout) private var large

    var body: some View {
        let layout = large
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            icon.resizable().scaledToFit().frame(width: 48, height: 48)
                .clipShape(.rect(cornerRadius: 12)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(account.nickname == "Expotion юнит" ? L("Expotion юнит") : account.nickname).expFont(.headline)
                if !email.isEmpty {
                    Text(email).expFont(.subheadline).foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, 7)
        .accessibilityElement(children: .combine)
    }
}

private struct ProfileAccountView: View {
    let icon: Image
    let email: String
    let onLogout: (() -> Void)?
    let surfaces: NutritionSurfaces
    @Environment(AccountSettings.self) private var account
    @Environment(\.deleteCurrentAccount) private var deleteCurrentAccount
    @Environment(\.expUsesLargeLayout) private var large
    @State private var confirmingDeletion = false
    private var deleting: Bool { account.deleting }
    @State private var failure: String?
    @State private var editing = false
    @State private var editingSheet = false
    @State private var draft = ""

    private var name: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var canSaveName: Bool {
        !name.isEmpty && name.count <= 40 && name != account.nickname && !account.saving && !deleting
    }

    private func saveName() {
        guard canSaveName else { return }
        let value = name
        editing = false
        editingSheet = false
        Task { await account.save(.name(value)) }
    }

    private var nicknameEditor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(L("Никнейм"))
                    .expFont(.title2, weight: .bold)
                    .accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
                TextField(L("Никнейм"), text: $draft)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit(saveName)
                    .expInputSurface()
                    .accessibilityIdentifier("account.nickname.input")
                Text(L("От 1 до 40 символов."))
                    .expFont(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ExpPrimaryButton(title: L("Сохранить"), action: saveName)
                    .disabled(!canSaveName)
                    .accessibilityIdentifier("account.nickname.save")
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) {
            ExpIconButton(title: L("Отмена"), icon: "xmark") { editingSheet = false }
                .accessibilityIdentifier("account.nickname.cancel")
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 8)
                .background(ExpCalcStyle.canvas)
        }
        .presentationBackground(ExpCalcStyle.canvas)
        .presentationDetents([.large])
    }

    @ViewBuilder private var deleteAction: some View {
        if deleting {
            ProgressView(L("Удаляем аккаунт…")).padding()
        } else {
            Button(role: .destructive) { confirmingDeletion = true } label: {
                Text(L("Удалить аккаунт"))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .tint(.red)
            .padding(.bottom, 12)
            .accessibilityIdentifier("profile.deleteAccount")
        }
    }

    var body: some View {
        SettingsList(title: L("Аккаунт")) {
            Section {
                ProfileIdentityRow(icon: icon, email: email)
                Button {
                    draft = account.nickname
                    if large { editingSheet = true }
                    else { editing = true }
                } label: {
                    ProfileSettingRow(title: L("Изменить никнейм"), icon: "pencil", color: .blue)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.primary)
                .accessibilityIdentifier("account.nickname")
                .disabled(account.saving || account.info == nil)
                if account.unavailable {
                    Button(L("Повторить загрузку профиля")) { Task { await account.refresh() } }
                }
            }
            if let onLogout {
                Section {
                    Button(role: .destructive, action: onLogout) {
                        ProfileSettingRow(title: L("Выйти из аккаунта"), icon: "rectangle.portrait.and.arrow.right", color: .red)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("account.logout")
                }
            }
            if large {
                Section {
                    deleteAction
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }
        }
        .navigationBarBackButtonHidden(deleting)
        .safeAreaInset(edge: .bottom) {
            if !large { deleteAction }
        }
        .disabled(deleting || account.saving)
        .sheet(isPresented: $editingSheet) { nicknameEditor }
        .alert(L("Никнейм"), isPresented: $editing) {
            TextField(L("Никнейм"), text: $draft).autocorrectionDisabled()
            Button(L("Сохранить"), action: saveName).disabled(!canSaveName)
            Button(L("Отмена"), role: .cancel) {}
        } message: { Text(L("От 1 до 40 символов.")) }
        .alert(L("Удалить аккаунт?"), isPresented: $confirmingDeletion) {
            Button(L("Удалить аккаунт"), role: .destructive) {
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
            Button(L("Отмена"), role: .cancel) {}
        } message: {
            Text(L("Аккаунт, дневник, история веса и несинхронизированные записи будут удалены без возможности восстановления."))
        }
        .alert(L("Не удалось удалить аккаунт"), isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) {
            Button(L("ОК"), role: .cancel) {}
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
        SettingsList(title: L("Документы и согласия")) {
            Section {
                document(.terms, title: L("Пользовательское соглашение"), icon: "doc.text.fill", color: .blue)
                document(.privacy, title: L("Политика конфиденциальности"), icon: "lock.fill", color: .indigo)
                document(.consent, title: L("Согласие на обработку персональных данных"), icon: "hand.raised.fill", color: .teal)
            } header: { Text(L("Документы")).expFont(.subheadline) }
            Section {
                if let info = account.info {
                    consent(L("Принимаю условия соглашения"), "terms", info.termsAccepted, .terms(!info.termsAccepted))
                    consent(L("Разрешаю обработку персональных данных"), "personalData", info.personalDataAccepted, .processing(!info.personalDataAccepted))
                } else if !account.unavailable {
                    ProgressView()
                }
                if account.unavailable {
                    Button(L("Повторить загрузку")) { Task { await account.refresh() } }
                }
            } header: { Text(L("Мои согласия")).expFont(.subheadline) }
            footer: {
                Text(L("После отзыва согласия мы запросим его снова при следующем входе."))
                    .expFont(.footnote)
            }
            Section {
                SettingsToggle(title: L("Обработка с помощью ИИ"), isOn: Binding(
                    get: { account.aiSharingAllowed }, set: { account.setAISharing($0) }
                ))
                .accessibilityIdentifier("consent.ai")
            } footer: {
                Text(AccountSettings.aiDisclosure).expFont(.footnote)
            }
            Section {
                SettingsToggle(title: L("Дообучение ИИ"), isOn: Binding(
                    get: { account.trainingAllowed },
                    set: { enabled in Task { _ = await account.setTraining(enabled) } }
                ))
                .disabled(account.trainingBusy)
                .accessibilityIdentifier("consent.training")
            } footer: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(AccountSettings.trainingDisclosure)
                    Text(L("Без согласия голосовой ввод недоступен. Продукты можно добавить вручную."))
                    if let error = account.trainingError { Text(error).foregroundStyle(.red) }
                }.expFont(.footnote)
            }
            .task { _ = await account.checkTraining() }
            if showsAnalytics, account.info?.personalDataAccepted == true || account.analyticsEnabled {
                Section {
                    SettingsToggle(title: L("Аналитика приложения"), isOn: Binding(
                        get: { account.analyticsEnabled }, set: { account.setAnalytics($0) }
                    ))
                } footer: {
                    Text(L("Яндекс AppMetrica получает технические данные устройства, статистику сеансов и способ ввода еды. Дневник и записи голоса не передаются."))
                        .expFont(.footnote)
                }
            }
        }
        .listSectionSpacing(16)
        .tint(ExpCalcStyle.green)
        .alert(L("Отозвать согласие?"), isPresented: Binding(
            get: { revoking != nil }, set: { if !$0 { revoking = nil } }
        ), presenting: revoking) { change in
            Button(L("Отозвать"), role: .destructive) { Task { await account.save(change) } }
            Button(L("Отмена"), role: .cancel) {}
        } message: { _ in Text(L("Записи дневника сохранятся. При следующем входе приложение снова запросит согласие.")) }
    }

    private func document(_ page: LegalDocument, title: String, icon: String, color: Color) -> some View {
        Link(destination: page.url) {
            ProfileSettingRow(title: title, icon: icon, color: color, external: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("document." + page.rawValue)
    }

    private func consent(_ title: String, _ id: String, _ accepted: Bool, _ change: AccountChange) -> some View {
        SettingsToggle(title: title, isOn: Binding(get: { accepted }, set: { value in
            if value { Task { await account.save(change) } }
            else { revoking = change }
        }))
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

    @Environment(\.expUsesLargeLayout) private var large

    var body: some View {
        Group {
            if large {
                HStack(spacing: 10) {
                    SettingIcon(symbol: icon, color: color)
                    VStack(alignment: .leading, spacing: 4) {
                        name.expFont(.body)
                        if let status {
                            Text(status).expFont(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    indicator
                }
                .padding(.vertical, 4)
            } else {
                HStack(spacing: 13) {
                    SettingIcon(symbol: icon, color: color)
                    if let status {
                        ViewThatFits(in: .horizontal) {
                            HStack {
                                name.fixedSize()
                                Spacer(minLength: 8)
                                Text(status).foregroundStyle(.secondary).fixedSize()
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                name
                                Text(status).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        name
                        Spacer(minLength: 0)
                    }
                    indicator
                }
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: 33)
        .contentShape(Rectangle())
        .alignmentGuide(.listRowSeparatorLeading) { [large] in $0[.leading] + (large ? 50 : 43) }
        .accessibilityElement(children: .combine)
    }

    private var name: some View {
        Text(title)
            .foregroundStyle(.primary)
    }

    @ViewBuilder private var indicator: some View {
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
