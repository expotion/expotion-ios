import SwiftUI

struct FeatureAccess: Codable, Equatable, Sendable {
    var dismissedTrial: String?
    var analyticsOptIn: Bool?
    var aiSharingOptIn: Bool?
    // Optional storage keeps older preferences decodable.
    private(set) var verifiedMembership: Bool?
    private(set) var widgetPreference: Bool?
    private(set) var waterPreference: Bool?
    var water: Bool {
        get { fullAccess && (waterPreference ?? true) }
        set { waterPreference = newValue }
    }
    var widgets: Bool {
        get { fullAccess && (widgetPreference ?? true) }
        set { widgetPreference = newValue }
    }
    var expert = false
    var weight = true
    var routine = false
    var voice = true
    var barcode = true
    var products = true
    var recipes = true
    // Optional for decoding preferences saved before layout and timed weighing were separated.
    private(set) var quickMenu: Bool?
    var usesQuickMenu: Bool {
        get { fullAccess && (quickMenu ?? expert) }
        set { quickMenu = newValue }
    }
    var advancedSearch: Bool { fullAccess }
    var fullAccess = true
    var expiresAt: Date?

    mutating func applyMembership(_ account: AccountInfo, now: Date) {
        fullAccess = account.fullAccess
        verifiedMembership = account.telegramVerified
        if account.telegramVerified {
            expiresAt = nil
            dismissedTrial = nil
        } else if let end = account.expiry {
            // A server timestamp can differ from first launch by a few seconds.
            // Keep a dismissal within this stage, but allow a newly crossed milestone.
            if let previous = expiresAt, let dismissedTrial {
                let old = TrialReminder(end: previous, now: now)
                let updated = TrialReminder(end: end, now: now)
                if old.marker == dismissedTrial && updated.stage >= old.stage {
                    self.dismissedTrial = updated.marker
                }
            }
            expiresAt = end
        }
    }

    func effective(at date: Date, voiceEnabled: Bool = true) -> Self {
        guard fullAccess, expiresAt.map({ date < $0 }) ?? true else {
            return Self(expert: false, weight: false, routine: false, voice: false,
                        barcode: false, products: false, recipes: false,
                        fullAccess: false, expiresAt: expiresAt)
        }
        // Remote restrictions only affect the UI and widget snapshot, never saved preferences.
        var access = self
        access.voice = voice && voiceEnabled
        return access
    }
}

extension EnvironmentValues {
    @Entry var featureAccess = FeatureAccess()
}

struct AccountInfo: Decodable, Sendable {
    let nickname: String
    let telegramUsername: String?
    let trialEndsAt: String
    let telegramVerified: Bool
    var telegramLoginEnabled: Bool?
    var telegramCheckPending: Bool?
    let termsAccepted: Bool
    let personalDataAccepted: Bool
    let fullAccess: Bool

    var expiry: Date? {
        guard !telegramVerified else { return nil }
        return (try? Date(trialEndsAt, strategy: .iso8601.time(includingFractionalSeconds: true)))
            ?? (try? Date(trialEndsAt, strategy: .iso8601))
    }
}

enum AccountChange: Encodable, Sendable {
    case name(String), telegram(String?), terms(Bool), processing(Bool)
    enum Key: String, CodingKey { case nickname, telegramUsername, termsAccepted, personalDataAccepted }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        switch self {
        case .name(let name): try values.encode(name, forKey: .nickname)
        case .telegram(let username): try values.encode(username, forKey: .telegramUsername)
        case .terms(let accepted): try values.encode(accepted, forKey: .termsAccepted)
        case .processing(let accepted): try values.encode(accepted, forKey: .personalDataAccepted)
        }
    }
}

@Observable @MainActor
final class AccountSettings {
    private let api: APIClient
    private let defaults: UserDefaults
    let scope: String
    private var key: String { "expotion.features." + scope }
    private(set) var info: AccountInfo?
    private(set) var saving = false
    private(set) var unavailable = false
    private(set) var preferences: FeatureAccess
    private var revision = 0
    var deleting = false

    func beginDeletion() {
        revision += 1
        deleting = true
    }
    var error: String?
    var nickname: String { info?.nickname ?? "Expotion юнит" }

    init(api: APIClient, defaults: UserDefaults = .standard, now: Date = .now) {
        self.api = api
        self.defaults = defaults
        scope = api.cacheEnvironment + "." + (api.userID ?? "guest")
        training = TrainingDelivery(scope: api.userID?.isEmpty == false ? scope : "",
                                    defaults: defaults, remote: api.voiceRemote)
        let legacy = defaults.bool(forKey: "expcalc.proMode")
        let cached = defaults.data(forKey: "expotion.features." + scope)
        preferences = cached.flatMap { try? JSONDecoder().decode(FeatureAccess.self, from: $0) }
            ?? FeatureAccess(expert: legacy, routine: legacy)
        if preferences.quickMenu == nil {
            preferences.usesQuickMenu = preferences.expert
        }
        reminderDate = now
        // Start on first use, even when /account is slow or unreachable.
        if preferences.expiresAt == nil && preferences.verifiedMembership != true {
            preferences.expiresAt = now.addingTimeInterval(30 * 86400)
            persist()
        }
    }

    var reminderDate = Date.now
    var waitingForTelegram = false
    private(set) var linking = false

    func dismissTrial(_ marker: String) {
        preferences.dismissedTrial = marker
        persist()
    }

    func telegramLink() async throws -> TelegramLink {
        guard !linking, !deleting else { throw APIError.invalidResponse }
        linking = true
        defer { linking = false }
        let link: TelegramLink = try await api.authRepository.http.send("account/telegram/link", method: "POST")
        guard link.isValid, !deleting else { throw APIError.invalidResponse }
        return link
    }

    func refreshOnReturn() async {
        await refresh()
        // A login can queue a membership check even when the cached status is verified.
        // Poll at 3, 8 and 15 seconds, then leave further retries to the regular refresh.
        let delays = info?.telegramCheckPending == true ? [3, 5, 7] : [2, 3, 5]
        for delay in delays {
            guard needsTelegramRefresh else { break }
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard needsTelegramRefresh else { break }
            await refresh()
        }
        if !Task.isCancelled { waitingForTelegram = false }
    }

    private var needsTelegramRefresh: Bool {
        !deleting && !unavailable && (info?.telegramCheckPending == true ||
            (waitingForTelegram && info?.telegramVerified != true))
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(preferences) {
            defaults.set(data, forKey: key)
        }
    }

    func set(_ path: WritableKeyPath<FeatureAccess, Bool>, _ value: Bool) {
        guard preferences.effective(at: .now).fullAccess else { return }
        preferences[keyPath: path] = value
        persist()
    }

    static let aiDisclosure = L("Для разбора еды Expotion передаёт описание, а если расшифровка на устройстве недоступна — аудиозапись, в OpenRouter и провайдеру модели. Для оценки КБЖУ передаются название и бренд продукта. Можно отказаться и заполнить вручную.")

    var aiSharingAllowed: Bool { preferences.aiSharingOptIn == true && !deleting }

    func setAISharing(_ enabled: Bool) {
        preferences.aiSharingOptIn = enabled && !deleting
        persist()
    }

    static let trainingDisclosure = L("Расшифровка, результат разбора и ваши исправления сохраняются на устройстве до отправки на сервер Expotion для дообучения ИИ. При отсутствии связи отправим позже. Аудиозапись вашего голоса не сохраняем, в том числе на вашем устройстве.")
    let training: TrainingDelivery
    var trainingAllowed: Bool { !deleting && training.allowed }
    var trainingBusy: Bool { training.busy && !trainingAllowed }
    var trainingError: String? { training.errorMessage }

    func checkTraining() async -> Bool {
        guard !deleting else { return false }
        if !trainingAllowed { await training.sync() }
        return trainingAllowed
    }

    func setTraining(_ enabled: Bool) async -> Bool {
        guard !deleting else { return false }
        return await training.decide(enabled)
    }

    func enqueueTraining(_ sample: TrainingExample) {
        guard trainingAllowed, sample.consentEpoch == training.consentEpoch else { return }
        training.enqueue(sample)
        Task { await training.sync() }
    }

    var analyticsEnabled: Bool {
        // The per-profile opt-in is only saved after confirmed consent, and cleared on revocation.
        preferences.analyticsOptIn == true && info?.personalDataAccepted != false && !deleting
    }

    func setAnalytics(_ enabled: Bool) {
        preferences.analyticsOptIn = enabled && info?.personalDataAccepted == true
        persist()
    }

    private func accept(_ account: AccountInfo) {
        if !account.personalDataAccepted { preferences.analyticsOptIn = nil }
        info = account
        unavailable = false
        reminderDate = .now
        preferences.applyMembership(account, now: reminderDate)
        persist()
    }

    func refresh() async {
        guard !saving, !deleting else { return }
        revision += 1
        let current = revision
        do {
            let response: AccountInfo = try await api.authRepository.http.send("account")
            guard current == revision, !Task.isCancelled else { return }
            accept(response)
        } catch {
            if current == revision && !Task.isCancelled { unavailable = true }
        }
    }

    @discardableResult
    func save(_ change: AccountChange) async -> Bool {
        guard !saving, !deleting else { return false }
        saving = true
        revision += 1
        defer { saving = false }
        do {
            let response: AccountInfo = try await api.authRepository.http.sendJSON("account", method: "PATCH", body: change)
            if case .processing(false) = change { setAISharing(false) }
            accept(response)
            return true
        } catch {
            self.error = ConnectionRegion.inlineMessage(for: error)
            return false
        }
    }
}

struct FeatureContainer<Content: View>: View {
    let api: APIClient
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScopedFeatures(api: api, content: content)
            .id(api.cacheEnvironment + "." + (api.userID ?? "guest"))
    }
}

private struct ScopedFeatures<Content: View>: View {
    let api: APIClient
    @State private var settings: AccountSettings
    @State private var now = Date.now
    @Environment(\.scenePhase) private var phase
    let content: () -> Content

    init(api: APIClient, content: @escaping () -> Content) {
        self.api = api
        _settings = State(initialValue: AccountSettings(api: api))
        self.content = content
    }

    var body: some View {
        content()
            .disabled(settings.deleting)
            .environment(settings)
            .environment(\.featureAccess, settings.preferences.effective(
                at: now, voiceEnabled: RemoteFeatures.shared.voiceEnabled
            ))
            .onChange(of: settings.analyticsEnabled, initial: true) { _, enabled in
                RemoteFeatures.shared.setAnalytics(enabled)
            }
            .onAppear { WatchVoiceInbox.shared.attach(api: api, settings: settings) }
            .onDisappear {
                WatchVoiceInbox.shared.detach(settings)
                RemoteFeatures.shared.setAnalytics(false)
            }
            .onReceive(NotificationCenter.default.publisher(for: .telegramAccountLinked)) { _ in
                Task { await settings.refresh() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .connectionRestored)) { _ in
                if settings.training.needsSync { Task { await settings.training.sync() } }
            }
            .task(id: phase) {
                guard phase == .active else { return }
                while !Task.isCancelled {
                    if settings.training.needsSync { await settings.training.sync() }
                    do { try await Task.sleep(for: .seconds(120)) } catch { return }
                }
            }
            .task(id: phase) {
                guard phase == .active else { return }
                now = .now
                settings.reminderDate = now
                RemoteFeatures.shared.refresh()
                await settings.refreshOnReturn()
                // The server owns the paused balance. Re-read it during long foreground sessions,
                // including a rejoin from another device or a membership without a username.
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(15 * 60)) } catch { return }
                    guard !Task.isCancelled, phase == .active else { return }
                    RemoteFeatures.shared.refresh()
                    await settings.refresh()
                    now = .now
                }
            }
            .task(id: settings.preferences.expiresAt) {
                now = .now
                guard let end = settings.preferences.expiresAt, end > now else { return }
                while end > Date.now {
                    let seconds = end.timeIntervalSinceNow
                    let nextDay = seconds - max(0, ceil(seconds / 86400) - 1) * 86400
                    do { try await Task.sleep(for: .seconds(max(0.1, nextDay))) } catch { return }
                    settings.reminderDate = .now
                }
                now = .now
                await settings.refresh()
            }
    }
}
