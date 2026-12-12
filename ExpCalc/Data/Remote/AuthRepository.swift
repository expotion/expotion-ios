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
        struct Response: Decodable { let ok: Bool; let retryAfter: Int? }
        let response: Response = try await http.sendJSON("auth/email/request", method: "POST", body: ["email": email])
        guard response.ok else { throw APIError.invalidResponse }
        return max(1, response.retryAfter ?? HTTPPolicy.defaultResendInterval)
    }

    func verify(email: String, code: String, guestToken: String?) async throws -> AuthSession {
        guard EmailChallenge.isCode(code) else { throw APIError.invalidRequest }
        var body = ["email": email, "code": code]
        body["guestToken"] = guestToken
        let response: AuthSession = try await http.sendJSON("auth/email/verify", method: "POST", body: body)
        guard !response.user.id.isEmpty, !response.user.email.isEmpty, !response.sessionToken.isEmpty else {
            throw APIError.invalidResponse
        }
        return response
    }
}

private struct UserEnvelope: Decodable { let user: User }
