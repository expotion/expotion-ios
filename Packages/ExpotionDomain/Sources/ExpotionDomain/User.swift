import Foundation

public struct User: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let email: String

    public init(
        id: String,
        email: String
    ) {
        self.id = id
        self.email = email
    }
}
