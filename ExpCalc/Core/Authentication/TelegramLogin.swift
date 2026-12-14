import Foundation
import Observation

@MainActor @Observable
final class TelegramLogin {
    static let shared = TelegramLogin()
    private(set) var code: String?

    func open(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == NutritionShortcut.diary.url.scheme, parts.host == "telegram-login",
              parts.path.isEmpty, parts.user == nil, parts.password == nil, parts.port == nil,
              parts.fragment == nil, let items = parts.queryItems, items.count == 1,
              items[0].name == "code", let code = items[0].value, Self.valid(code)
        else { return false }
        self.code = code
        return true
    }

    nonisolated static func valid(_ code: String) -> Bool {
        code.utf8.count == 43 && code.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }
    }

    func take() -> String? {
        defer { code = nil }
        return code
    }
}

enum TelegramVerification: Decodable, Sendable {
    case linked
    case requiresEmailVerification
    case signedIn(AuthSession, guestToken: String?)

    private enum Keys: CodingKey { case linked, requiresEmailVerification, user, sessionToken, isGuest, guestToken }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        if try values.decodeIfPresent(Bool.self, forKey: .requiresEmailVerification) == true {
            guard !values.contains(.sessionToken), !values.contains(.user), !values.contains(.guestToken),
                  try values.decodeIfPresent(Bool.self, forKey: .linked) != true else { throw APIError.invalidResponse }
            self = .requiresEmailVerification
            return
        }
        if try values.decodeIfPresent(Bool.self, forKey: .linked) == true {
            guard !values.contains(.sessionToken), !values.contains(.user) else { throw APIError.invalidResponse }
            self = .linked
            return
        }
        let auth = try AuthSession(from: decoder)
        let guest = try values.decode(Bool.self, forKey: .isGuest)
        let token = try values.decodeIfPresent(String.self, forKey: .guestToken)
        guard !auth.user.id.isEmpty, !auth.sessionToken.isEmpty, !auth.user.email.isEmpty,
              guest ? (token?.isEmpty == false) : token == nil else { throw APIError.invalidResponse }
        self = .signedIn(auth, guestToken: token)
    }
}

extension AuthRepository {
    func verifyTelegram(code: String, guestToken: String?) async throws -> TelegramVerification {
        guard TelegramLogin.valid(code) else { throw APIError.invalidRequest }
        var body = ["code": code]
        body["guestToken"] = guestToken
        return try await http.sendJSON("auth/telegram/verify", method: "POST", body: body)
    }
}

extension Notification.Name {
    static let telegramAccountLinked = Notification.Name("expotion.telegramAccountLinked")
}
