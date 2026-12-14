import Foundation

/// Shared with the session vault so resuming a challenge never restarts either timer.
struct EmailChallenge: Codable, Equatable, Sendable {
    static let codeLength = 6
    static let lifetime: TimeInterval = 10 * 60

    let email: String
    let expiresAt: Date
    let resendAt: Date
    let consents: EmailConsents?
    var telegramCode: String?

    static func issued(to email: String, at date: Date, retryAfter seconds: Int, consents: EmailConsents? = nil) -> Self {
        Self(email: email, expiresAt: date.addingTimeInterval(lifetime),
             resendAt: date.addingTimeInterval(TimeInterval(seconds)), consents: consents)
    }

    static func isCode(_ value: String) -> Bool {
        value.count == codeLength && value.allSatisfy { $0.isASCII && $0.isNumber }
    }
}
