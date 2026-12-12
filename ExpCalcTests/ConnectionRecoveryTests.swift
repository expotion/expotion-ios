import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct ConnectionRecoveryTests {
    @MainActor final class Attempts { var count = 0 }

    @Test func healthyRouteCannotAnnounceAFailedDiary() async {
        let attempts = Attempts()
        let clock = ContinuousClock()
        let start = clock.now
        let result = await ConnectionCheck.confirmedRecovery(
            origins: [APIClient.development], timeout: .milliseconds(100),
            interval: .milliseconds(30), probe: { _ in true }
        ) {
            attempts.count += 1
            return false
        }
        #expect(!result)
        #expect(clock.now - start >= .milliseconds(100))
        #expect((1...4).contains(attempts.count))
    }

    @Test func parallelRoutesShareOneDiaryRetryPerRound() async {
        let attempts = Attempts()
        let result = await ConnectionCheck.confirmedRecovery(
            origins: Array(repeating: APIClient.development, count: 8),
            timeout: .seconds(2), interval: .milliseconds(10), probe: { _ in true }
        ) {
            attempts.count += 1
            return attempts.count == 2
        }
        #expect(result)
        #expect(attempts.count == 2)
    }
}

private actor ProbeTransport: HTTPTransport {
    private(set) var paths: [String] = []

    func data(for request: APIRequest) async throws -> Data {
        paths.append(request.method + " " + request.path)
        if request.path == "entries" { throw APIError.failed(status: 503, message: "") }
        return Data()
    }
}

extension ConnectionRecoveryTests {
    @Test func healthySessionCannotMaskDiaryFailureOrReplayWrites() async {
        let transport = ProbeTransport()
        let write = APIRequest(path: "entries", method: "POST", query: [], contentType: nil, body: Data(), timeout: 1)
        let read = APIRequest(path: "entries", method: "GET", query: [], contentType: nil, body: nil, timeout: 1)
        #expect(await ConnectionCheck.verifyReads([write], using: transport))
        let ready = await ConnectionCheck.verifyReads([write, read], using: transport)
        #expect(!ready)
        #expect(await transport.paths == ["GET auth/session", "GET entries"])
    }
}
