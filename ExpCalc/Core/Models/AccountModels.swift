import Foundation

struct AuthSession: Codable, Sendable {
    let user: User
    let sessionToken: String
}
