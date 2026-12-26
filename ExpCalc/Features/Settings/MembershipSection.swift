import SwiftUI
import ExpotionDesign

struct TelegramLink: Decodable {
    let deepLink: URL
    let url: URL

    var isValid: Bool {
        guard let app = URLComponents(url: deepLink, resolvingAgainstBaseURL: false),
              let web = URLComponents(url: url, resolvingAgainstBaseURL: false),
              app.scheme == "tg", app.host == "resolve", app.path.isEmpty,
              web.scheme == "https", web.host == "t.me", web.path == "/expotion_bot",
              app.queryItems?.count == 2, web.queryItems?.count == 1,
              app.queryItems?.contains(URLQueryItem(name: "domain", value: "expotion_bot")) == true,
              let start = web.queryItems?.first, start.name == "start", start.value?.isEmpty == false,
              app.queryItems?.contains(start) == true else { return false }
        for component in [app, web] {
            if component.user != nil || component.password != nil { return false }
            if component.port != nil || component.fragment != nil { return false }
        }
        return true
    }
}

struct TrialReminder {
    let days: Int
    let marker: String
    let stage: Int

    init(end: Date, now: Date) {
        let remaining = max(0, Int(ceil(end.timeIntervalSince(now) / 86400)))
        days = min(30, remaining)
        stage = [1, 3, 7, 15].first { remaining <= $0 } ?? 30
        marker = "\(Int(end.timeIntervalSince1970)).\(stage)"
    }

    func isVisible(bannerEnabled: Bool, dismissible: Bool, dismissedMarker: String?) -> Bool {
        bannerEnabled && (!dismissible || marker != dismissedMarker)
    }
}

struct MembershipSection: View {
    let dismissible: Bool
    @Environment(AccountSettings.self) private var account
    @Environment(\.openURL) private var openURL
    @Environment(\.expUsesLargeLayout) private var large
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var failure: String?
    private static let telegramBlue = Color(red: 0, green: 136 / 255, blue: 204 / 255)

    var body: some View {
        if !dismissible, account.info?.telegramVerified == true,
           account.info?.telegramLoginEnabled == false {
            Section {
                Button(action: openBot) {
                    Label(account.linking ? L("Открываем бота…") : L("Проверить подписку в Telegram"),
                          systemImage: "paperplane.fill")
                        .expFont(.body)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .disabled(account.linking)
                .accessibilityIdentifier("membership.recheck")
            } footer: {
                if let failure { Text(failure).foregroundStyle(.red) }
            }
        } else if let end = account.preferences.expiresAt {
            let reminder = TrialReminder(end: end, now: account.reminderDate)
            if reminder.isVisible(bannerEnabled: RemoteFeatures.shared.telegramBannerEnabled,
                                  dismissible: dismissible, dismissedMarker: account.preferences.dismissedTrial) {
                Section {
                    card(reminder, end: end)
                        .padding(.vertical, 8)
                        .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private func cardHeader(_ reminder: TrialReminder) -> some View {
        let title = reminder.days > 0 ? L("Бесплатный\nполный доступ") : L("Базовый доступ")
        let heading = Text(large ? title.replacingOccurrences(of: "\n", with: " ") : title)
            .expFont(.title3, weight: .bold)
            .foregroundStyle(ExpCalcStyle.green)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        HStack(spacing: 6) {
            MembershipHeart()
                .frame(width: 68, height: 68)
                .padding(.leading, -10)
                .padding(.vertical, -6)
                .accessibilityHidden(true)
            if !large { heading }
            Spacer(minLength: 0)
            if dismissible {
                Button {
                    account.dismissTrial(reminder.marker)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: large ? 30 : 23))
                        .foregroundStyle(.secondary, Color(uiColor: .tertiarySystemFill))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .padding(.trailing, large ? 0 : -10)
                .accessibilityLabel(L("Скрыть напоминание"))
                .accessibilityIdentifier("membership.dismiss")
            }
        }
        if large { heading }
    }

    private func card(_ reminder: TrialReminder, end: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            cardHeader(reminder)
            Text(L("Чтобы пользоваться текущими функциями, бесплатно вступите в группу Expotion в Telegram."))
            if reminder.days > 0 {
                Text(L("Без подтверждения участия с %@ останутся только дневник и обычный поиск.", end.formatted(date: .long, time: .omitted)))
                    .expFont(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    let bar = MembershipDays(days: reminder.days, progress: Double(reminder.days) / 30)
                    bar
                    Text(verbatim: String(reminder.days)).expFont(.headline).monospacedDigit()
                        .foregroundStyle(large || contrast == .increased ? Color.primary : bar.active)
                        .accessibilityHidden(true)
                }
            } else {
                Text(L("Сейчас доступны дневник и обычный поиск."))
                    .expFont(.caption)
                    .foregroundStyle(.secondary)
            }
            Button {
                open(URL(string: "tg://resolve?domain=expotion")!, fallback: URL(string: "https://t.me/expotion")!)
            } label: {
                let layout = large ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Image("TelegramMark")
                        .resizable().scaledToFit().frame(width: 21, height: 21)
                        .accessibilityHidden(true)
                    Text(L("Вступить в группу")).expFont(.headline, weight: .semibold)
                }
                .foregroundStyle(.white)
                .modifier(AccessButtonLabel())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(contrast == .increased ? Color(red: 0, green: 0.39, blue: 0.60) : Self.telegramBlue).interactive(),
                         in: .rect(cornerRadius: 24))
            .accessibilityHint(L("Открывает группу Expotion в Telegram"))
            .accessibilityIdentifier("membership.join")
            Button(action: openBot) {
                Text(account.linking ? L("Открываем бота…") : L("Проверить"))
                    .expFont(.headline)
                    .modifier(AccessButtonLabel())
            }
            .buttonStyle(.plain).foregroundStyle(ExpCalcStyle.green)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
            .disabled(account.linking)
            .accessibilityIdentifier("membership.verify")
            if let failure { Text(failure).foregroundStyle(.red).expFont(.footnote) }
        }
        .expFont(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func openBot() {
        failure = nil
        Task {
            do {
                let link = try await account.telegramLink()
                guard !Task.isCancelled else { return }
                account.waitingForTelegram = true
                open(link.deepLink, fallback: link.url)
            } catch {
                failure = L("Не удалось получить ссылку. Попробуйте ещё раз.")
            }
        }
    }

    private func open(_ url: URL, fallback: URL) {
        openURL(url) { success in
            if !success {
                openURL(fallback) { opened in
                    if !opened { failure = L("Не удалось открыть Telegram.") }
                }
            }
        }
    }
}

private struct AccessButtonLabel: ViewModifier {
    @Environment(\.expUsesLargeLayout) private var large

    func body(content: Content) -> some View {
        content
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, large ? 10 : 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(.rect(cornerRadius: 24))
    }
}
