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
}

struct MembershipSection: View {
    let dismissible: Bool
    @Environment(AccountSettings.self) private var account
    @Environment(\.openURL) private var openURL
    @State private var failure: String?
    private static let telegramBlue = Color(red: 0, green: 136 / 255, blue: 204 / 255)

    var body: some View {
        if !dismissible, let info = account.info, info.telegramVerified,
           let enabled = info.telegramLoginEnabled {
            Section {
                if enabled {
                    telegramRow("Вход через Telegram", status: "Вкл.")
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("membership.loginEnabled")
                } else {
                    Button(action: openBot) {
                        telegramRow(account.linking ? "Открываем бота…" : "Разрешить вход через Telegram")
                    }
                    .disabled(account.linking)
                    .accessibilityHint("Открывает бота Expotion для подтверждения входа")
                    .accessibilityIdentifier("membership.enableLogin")
                }
            } footer: {
                if !enabled, let failure { Text(failure).foregroundStyle(.red) }
            }
        } else if let end = account.preferences.expiresAt {
            let reminder = TrialReminder(end: end, now: account.reminderDate)
            if !dismissible || reminder.marker != account.preferences.dismissedTrial {
                Section {
                    card(reminder, end: end)
                        .padding(.vertical, 8)
                        .buttonStyle(.plain)
                }
            }
        }
    }

    private func card(_ reminder: TrialReminder, end: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                MembershipHeart()
                    .frame(width: 68, height: 68)
                    .padding(.leading, -10)
                    .padding(.vertical, -6)
                    .accessibilityHidden(true)
                Text(reminder.days > 0 ? "Бесплатный\nполный доступ" : "Базовый доступ")
                    .expFont(.title3, weight: .bold)
                    .foregroundStyle(ExpCalcStyle.green)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if dismissible {
                    Button {
                        account.dismissTrial(reminder.marker)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 23)).foregroundStyle(.secondary, Color(uiColor: .tertiarySystemFill))
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .padding(.trailing, -10)
                    .accessibilityLabel("Скрыть напоминание")
                    .accessibilityIdentifier("membership.dismiss")
                }
            }
            Text("Чтобы пользоваться текущими функциями, бесплатно вступите в группу Expotion в Telegram.")
            if reminder.days > 0 {
                Text("Без подтверждения участия с \(end.formatted(date: .long, time: .omitted)) останутся только дневник и обычный поиск.")
                    .expFont(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    let bar = MembershipDays(days: reminder.days, progress: Double(reminder.days) / 30)
                    bar
                    Text(verbatim: String(reminder.days)).expFont(.headline).monospacedDigit()
                        .foregroundStyle(bar.active).accessibilityHidden(true)
                }
            } else {
                Text("Сейчас доступны дневник и обычный поиск.")
                    .expFont(.caption)
                    .foregroundStyle(.secondary)
            }
            Button {
                open(URL(string: "tg://resolve?domain=expotion")!, fallback: URL(string: "https://t.me/expotion")!)
            } label: {
                HStack(spacing: 8) {
                    Image("TelegramMark")
                        .resizable().scaledToFit().frame(width: 21, height: 21)
                        .accessibilityHidden(true)
                    Text("Вступить в группу").expFont(.headline, weight: .semibold)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(Self.telegramBlue).interactive(), in: .capsule)
            .accessibilityHint("Открывает группу Expotion в Telegram")
            .accessibilityIdentifier("membership.join")
            Button(action: openBot) {
                Text(account.linking ? "Открываем бота…" : "Проверить")
                    .expFont(.headline).frame(maxWidth: .infinity, minHeight: 48).contentShape(Capsule())
            }
            .buttonStyle(.plain).foregroundStyle(ExpCalcStyle.green)
            .glassEffect(.regular.interactive(), in: .capsule)
            .disabled(account.linking)
            .accessibilityIdentifier("membership.verify")
            if let failure { Text(failure).foregroundStyle(.red).expFont(.footnote) }
        }
        .expFont(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func telegramRow(_ title: String, status: String? = nil) -> some View {
        HStack(spacing: 13) {
            Image("TelegramMark")
                .resizable().scaledToFit().frame(width: 18, height: 18)
                .frame(width: 30, height: 30)
                .background(Self.telegramBlue.gradient, in: .rect(cornerRadius: 7))
                .accessibilityHidden(true)
            Text(title).foregroundStyle(.primary)
            Spacer(minLength: 0)
            if let status { Text(status).foregroundStyle(.secondary) }
        }
        .frame(minHeight: 33)
        .contentShape(Rectangle())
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
                failure = "Не удалось получить ссылку. Попробуйте ещё раз."
            }
        }
    }

    private func open(_ url: URL, fallback: URL) {
        openURL(url) { success in
            if !success {
                openURL(fallback) { opened in
                    if !opened { failure = "Не удалось открыть Telegram." }
                }
            }
        }
    }
}
