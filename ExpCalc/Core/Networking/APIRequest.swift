import Foundation

enum HTTPPolicy {
    static let requestTimeout: TimeInterval = 60
    static let readTimeout: TimeInterval = 5
    static let standbyDelay: Duration = .milliseconds(800)
    static let defaultResendInterval = 60

    static func needsCheck(_ error: Error) -> Bool {
        if case APIError.noReadyRoute = error { return true }
        return APIRoutes.shouldSwitch(after: error)
    }
}

struct APIRequest: Sendable {
    let path: String
    let method: String
    let query: [URLQueryItem]
    let contentType: String?
    let body: Data?
    let timeout: TimeInterval
    var voiceRequestID: UUID? = nil
    var trainingRevision: Int? = nil

    var isAuthentication: Bool { path.hasPrefix("auth/") }
    var isRead: Bool { method == "GET" }
}
