import Foundation

struct AuthRepository: Sendable {
    let http: HTTPClient
    let userID: String?

    func currentUser() async throws -> User {
        let response: UserEnvelope = try await http.send("auth/session")
        guard response.user.id == userID else { throw APIError.invalidResponse }
        return response.user
    }

    func deleteAccount() async throws {
        guard userID?.isEmpty == false else { throw APIError.invalidRequest }
        struct Response: Decodable { let ok: Bool }
        let response: Response = try await http.send("account", method: "DELETE")
        guard response.ok else { throw APIError.invalidResponse }
    }

    func logout() async throws {
        struct Response: Decodable { let ok: Bool }
        let response: Response = try await http.send("auth/logout", method: "POST")
        guard response.ok else { throw APIError.invalidResponse }
    }

    func guest(token: String) async throws -> AuthSession {
        let response: AuthSession = try await http.send(
            "auth/guest", method: "POST", contentType: "application/json",
            body: JSONEncoder().encode(["guestToken": token]), timeout: HTTPPolicy.readTimeout
        )
        guard !response.user.id.isEmpty, !response.sessionToken.isEmpty else { throw APIError.invalidResponse }
        return response
    }

    func requiredConsents(email: String) async throws -> EmailConsents {
        struct Response: Decodable { let requiredConsents: EmailConsents }
        let response: Response = try await http.sendJSON("auth/email/consents", method: "POST", body: ["email": email])
        let required = response.requiredConsents
        guard required.terms != "", required.personalData != "" else { throw APIError.invalidResponse }
        return required
    }

    func requestCode(email: String, consents: EmailConsents) async throws -> Int {
        struct Request: Encodable { let email: String; let consents: EmailConsents }
        struct Response: Decodable { let ok: Bool; let retryAfter: Int?; let consentFlow: Int? }
        let response: Response = try await http.sendJSON("auth/email/request", method: "POST",
                                                     body: Request(email: email, consents: consents))
        guard response.ok else { throw APIError.invalidResponse }
        guard response.consentFlow == 2 else {
            throw APIError.failed(status: 426, message: L("Проверка согласий временно недоступна. Попробуйте позже."))
        }
        return max(1, response.retryAfter ?? HTTPPolicy.defaultResendInterval)
    }

    func verify(email: String, code: String, guestToken: String?, telegramCode: String? = nil) async throws -> AuthSession {
        guard EmailChallenge.isCode(code) else { throw APIError.invalidRequest }
        var body = ["email": email, "code": code]
        body["guestToken"] = guestToken
        body["telegramCode"] = telegramCode
        let response: AuthSession = try await http.sendJSON("auth/email/verify", method: "POST", body: body)
        guard !response.user.id.isEmpty, !response.user.email.isEmpty, !response.sessionToken.isEmpty else {
            throw APIError.invalidResponse
        }
        return response
    }
}

/// Omitted keys mean the user has made no decision about that document in this request.
struct EmailConsents: Codable, Equatable, Sendable {
    var terms: String?
    var personalData: String?
}

private struct UserEnvelope: Decodable { let user: User }
