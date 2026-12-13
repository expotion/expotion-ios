import Foundation
import Observation

@MainActor @Observable
final class EmailLoginModel {
    enum Field { case email, code }
    enum Result { case sent, signedIn }

    var address = "" {
        didSet { failure = nil }
    }
    private(set) var requiredConsents: EmailConsents?
    var termsAccepted = false
    var personalDataAccepted = false

    private func resetConsents(_ required: EmailConsents? = nil) {
        requiredConsents = required
        termsAccepted = false
        personalDataAccepted = false
    }
    private(set) var code = ""
    private(set) var failure: String?
    private(set) var delivery = 0
    private(set) var verifying = false
    private(set) var expiresAt: Date?
    private(set) var operation: Task<Void, Never>?
    private var lastChallenge: EmailChallenge?
    private var retryAt = Date.distantPast
    private let now: () -> Date

    init(now: @escaping () -> Date = { .now }) {
        self.now = now
    }

    var email: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }
    var validEmail: Bool {
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && parts.allSatisfy { !$0.isEmpty } && !email.contains(where: \.isWhitespace)
    }
    var isGmail: Bool { email.lowercased().hasSuffix("@gmail.com") }
    var completeCode: Bool { EmailChallenge.isCode(code) }

    func restore(initialEmail: String, pending: EmailChallenge?) {
        address = pending?.email ?? initialEmail
        resetConsents()
        lastChallenge = pending
        expiresAt = pending?.expiresAt
    }

    func changeAddress() {
        resetConsents()
        code = ""
        failure = nil
        expiresAt = nil
        // Keep the resend deadline if the user re-enters the same address.
    }

    func enterCode(_ input: String) {
        code = String(input.lazy.filter { $0.isASCII && $0.isNumber }.prefix(EmailChallenge.codeLength))
        failure = nil
    }

    func waitSeconds(at date: Date) -> Int {
        let resendAt = lastChallenge.flatMap { $0.email == email ? $0.resendAt : nil } ?? .distantPast
        return max(0, Int(ceil(max(resendAt, retryAt).timeIntervalSince(date))))
    }

    func canSubmit(_ field: Field, at date: Date) -> Bool {
        guard operation == nil, date >= retryAt, validEmail else { return false }
        switch field {
        case .email:
            return waitSeconds(at: date) == 0
        case .code:
            guard let expiresAt else { return false }
            return date < expiresAt && completeCode && lastChallenge?.email == email
                && (requiredConsents?.terms == nil || termsAccepted)
                && (requiredConsents?.personalData == nil || personalDataAccepted)
        }
    }

    func submit(
        _ field: Field,
        request: @escaping @MainActor (String) async throws -> Int,
        verify: @escaping @MainActor (String, String, EmailConsents) async throws -> Void,
        completed: @escaping @MainActor (Result) -> Void
    ) {
        guard canSubmit(field, at: now()) else { return }
        if field == .email { delivery += 1 }
        failure = nil
        let destination = email
        let digits = code
        let consents = requiredConsents ?? EmailConsents()
        operation = Task { @MainActor in
            defer { self.operation = nil }
            do {
                try Task.checkCancellation()
                switch field {
                case .email:
                    let retry = try await request(destination)
                    try Task.checkCancellation()
                    let challenge = EmailChallenge.issued(to: destination, at: self.now(), retryAfter: retry)
                    self.resetConsents()
                    self.code = ""
                    self.lastChallenge = challenge
                    self.expiresAt = challenge.expiresAt
                    completed(.sent)
                case .code:
                    self.verifying = true
                    defer { self.verifying = false }
                    try await verify(destination, digits, consents)
                    try Task.checkCancellation()
                    completed(.signedIn)
                }
            } catch {
                guard !Task.isCancelled else { return }
                if let required = error as? EmailConsents {
                    self.resetConsents(required)
                } else if let limit = error as? EmailRateLimit {
                    self.retryAt = self.now().addingTimeInterval(TimeInterval(limit.seconds))
                    self.failure = "Слишком много попыток. Попробуйте позже."
                } else {
                    if self.requiredConsents != nil, field == .code,
                       case APIError.failed(status: 400, message: _) = error {
                        // A newer code may have invalidated this one on another device.
                        self.resetConsents()
                        self.code = ""
                    }
                    self.failure = ConnectionRegion.inlineMessage(for: error)
                }
            }
        }
    }
}
