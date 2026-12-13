import Foundation

struct AuthRepository: Sendable {
    let http: HTTPClient
    let userID: String?

    func currentUser() async throws -> User {
        let response: UserEnvelope = try await http.send("auth/session")
        guard response.user.id == userID else { throw APIError.invalidResponse }
        return response.user
    }

    func logout() async throws {
        struct Response: Decodable { let ok: Bool }
        let response: Response = try await http.send("auth/logout", method: "POST")
        guard response.ok else { throw APIError.invalidResponse }
    }

    func guest(token: String) async throws -> AuthSession {
        let response: AuthSession = try await http.sendJSON("auth/guest", method: "POST", body: ["guestToken": token])
        guard !response.user.id.isEmpty, !response.sessionToken.isEmpty else { throw APIError.invalidResponse }
        return response
    }

    func requestCode(email: String) async throws -> Int {
        struct Response: Decodable { let ok: Bool; let retryAfter: Int?; let consentFlow: Int? }
        let response: Response = try await http.sendJSON("auth/email/request", method: "POST", body: ["email": email])
        guard response.ok else { throw APIError.invalidResponse }
        guard response.consentFlow == 1 else {
            throw APIError.failed(status: 426, message: "Проверка согласий временно недоступна. Попробуйте позже.")
        }
        return max(1, response.retryAfter ?? HTTPPolicy.defaultResendInterval)
    }

    func verify(email: String, code: String, guestToken: String?, consents: EmailConsents) async throws -> AuthSession {
        struct Request: Encodable {
            let email: String
            let code: String
            let guestToken: String?
            let consents: EmailConsents
        }
        struct Response: Decodable {
            let requiredConsents: EmailConsents?
            let user: User?
            let sessionToken: String?
        }
        guard EmailChallenge.isCode(code) else { throw APIError.invalidRequest }
        let body = Request(email: email, code: code, guestToken: guestToken, consents: consents)
        let response: Response = try await http.sendJSON("auth/email/verify", method: "POST", body: body)
        if let required = response.requiredConsents {
            let versions = [required.terms, required.personalData].compactMap { $0 }
            guard response.sessionToken == nil, !versions.isEmpty, versions.allSatisfy({ !$0.isEmpty }) else {
                throw APIError.invalidResponse
            }
            throw required
        }
        guard let user = response.user, !user.id.isEmpty, !user.email.isEmpty,
              let token = response.sessionToken, !token.isEmpty else { throw APIError.invalidResponse }
        return AuthSession(user: user, sessionToken: token)
    }
}

/// Omitted keys mean the user has made no decision about that document in this request.
struct EmailConsents: Codable, Equatable, Sendable, Error {
    var terms: String?
    var personalData: String?
}

private struct UserEnvelope: Decodable { let user: User }
