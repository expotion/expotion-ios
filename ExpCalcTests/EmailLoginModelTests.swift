import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct EmailLoginModelTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func addressNormalizationAndSingleRequest() async {
        let form = EmailLoginModel(now: { start })
        form.address = " user @gmail.com "
        #expect(!form.validEmail)
        form.address = " user@GMAIL.com "
        #expect(form.isGmail)
        #expect(!form.canSubmit(.email, at: start))
        await form.checkConsents { _ in EmailConsents() }
        #expect(form.canSubmit(.email, at: start))
        var sent: [String] = []
        var deliveries = 0
        for _ in 0..<2 {
            form.submit(.email, request: { address, _ in
                sent.append(address)
                return 60
            }, verify: { _, _ in Issue.record("Unexpected verification") }) { result in
                if case .sent = result { deliveries += 1 }
            }
        }
        await form.operation?.value
        #expect(sent == ["user@GMAIL.com"])
        #expect(deliveries == 1)
        #expect(form.delivery == 1)
        #expect(form.expiresAt == start.addingTimeInterval(600))
        #expect(form.waitSeconds(at: start.addingTimeInterval(59.1)) == 1)
        #expect(form.canSubmit(.email, at: start.addingTimeInterval(60)))
    }

    @Test func restoredChallengePreservesDeadlineAndLeadingZero() async {
        let pending = EmailChallenge.issued(to: "qa@example.invalid", at: start, retryAfter: 60)
        let form = EmailLoginModel(now: { start })
        form.restore(initialEmail: "", pending: pending)
        #expect(form.email == pending.email)
        #expect(form.requiredConsents == nil)
        #expect(!form.canSubmit(.email, at: start))
        form.enterCode("01x23٤5")
        #expect(!form.canSubmit(.code, at: start))
        form.enterCode("01 23456")
        #expect(!form.canSubmit(.code, at: pending.expiresAt))
        var verified = false
        form.submit(.code, request: { _, _ in Issue.record("Unexpected resend"); return 0 }, verify: { email, code in
            #expect(email == pending.email)
            #expect(code == "012345")
        }) { result in
            if case .signedIn = result { verified = true }
        }
        await form.operation?.value
        #expect(verified)
        #expect(!form.verifying)
    }

    @Test func changingAddressPreservesOriginalResendWindow() async {
        let pending = EmailChallenge.issued(to: "qa@example.invalid", at: start, retryAfter: 60)
        let form = EmailLoginModel()
        form.restore(initialEmail: "", pending: pending)
        form.enterCode("0123")
        form.changeAddress()
        #expect(form.code.isEmpty)
        #expect(form.expiresAt == nil)
        #expect(!form.canSubmit(.email, at: start))
        form.address = "other@example.invalid"
        await form.checkConsents { _ in EmailConsents() }
        #expect(form.canSubmit(.email, at: start))
        form.address = pending.email
        #expect(!form.canSubmit(.email, at: start))
    }

    @Test func throttleSurvivesChangeOfAddress() async {
        let form = EmailLoginModel(now: { start })
        form.address = "qa@example.invalid"
        await form.checkConsents { _ in EmailConsents() }
        form.submit(.email, request: { _, _ in throw EmailRateLimit(seconds: 27) },
                    verify: { _, _ in Issue.record("Unexpected verification") },
                    completed: { _ in Issue.record("Expected rate limiting") })
        await form.operation?.value
        #expect(form.failure != nil)
        form.address = "other@example.invalid"
        await form.checkConsents { _ in EmailConsents() }
        #expect(form.failure == nil)
        #expect(form.waitSeconds(at: start) == 27)
        #expect(!form.canSubmit(.email, at: start))
        #expect(form.canSubmit(.email, at: start.addingTimeInterval(27)))
    }


    @Test(arguments: [EmailConsents(), EmailConsents(terms: "1"), EmailConsents(personalData: "2"),
                      EmailConsents(terms: "1", personalData: "2")])
    func serverDecidesBeforeDelivery(required: EmailConsents) async {
        let form = EmailLoginModel(now: { start })
        form.address = "qa@example.invalid"
        await form.checkConsents { _ in required }
        #expect(form.canSubmit(.email, at: start) == (required == EmailConsents()))
        form.termsAccepted = required.terms != nil
        #expect(form.canSubmit(.email, at: start) == (required.personalData == nil))
        form.personalDataAccepted = required.personalData != nil
        #expect(form.canSubmit(.email, at: start))
        form.submit(.email, request: { _, sent in
            #expect(sent == required)
            return 60
        }, verify: { _, _ in Issue.record("Unexpected verification") }, completed: { _ in })
        await form.operation?.value
        #expect(form.requiredConsents == nil)
        form.enterCode("012345")
        #expect(form.canSubmit(.code, at: start))
        form.changeAddress()
        #expect(!form.termsAccepted && !form.personalDataAccepted)
    }

    @Test func staleLookupAndNetworkFailureNeverAllowSending() async {
        let form = EmailLoginModel(now: { start })
        form.address = "first@example.invalid"
        await form.checkConsents { _ in
            form.address = "second@example.invalid"
            return EmailConsents()
        }
        #expect(form.requiredConsents == nil)
        await form.checkConsents { _ in throw URLError(.timedOut) }
        #expect(form.lookupFailed)
        #expect(!form.canSubmit(.email, at: start))
        form.retryLookup()
        await form.checkConsents { _ in EmailConsents() }
        #expect(form.canSubmit(.email, at: start))
    }
}
