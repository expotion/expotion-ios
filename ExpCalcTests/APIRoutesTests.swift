import Foundation
import Synchronization
import Testing
@testable import ExpCalc

@Suite(.serialized) struct APIRoutesTests {
    private let primary = URL(string: "https://primary.test.invalid")!
    private let reserve = URL(string: "https://reserve.test.invalid")!

    @Test(arguments: [
        "https://api-relay.expotion.tech", "https://api-relay-cf.expotion.tech",
        "https://api-zrh.expotion.tech", "https://api-zrh-cf.expotion.tech",
    ])
    func selectsRelayWhenItIsTheOnlyReadyProductionOrigin(_ address: String) async throws {
        let relay = try #require(URL(string: address))
        let routes = APIRoutes(origins: APIRoutes.productionOrigins) { $0 == relay }
        #expect(try await routes.origin() == relay)
    }

    @Test func picksFirstReadyOriginAndChecksAgainAfterNetworkChange() async throws {
        let preferred = Mutex(primary)
        let routes = APIRoutes(origins: [reserve, primary]) { origin in
            preferred.withLock { origin == $0 }
        }

        #expect(try await routes.origin() == primary)
        preferred.withLock { $0 = reserve }
        #expect(try await routes.origin() == primary)

        await routes.networkChanged()
        #expect(try await routes.origin() == reserve)
    }

    @Test func rejectsUnreadyCachedAndUnexpectedResponses() throws {
        func ready(_ body: String, status: Int = 200, headers: [String: String] = [:]) throws -> Bool {
            let response = try #require(HTTPURLResponse(
                url: primary.appending(path: "_expotion/ready"), statusCode: status,
                httpVersion: nil, headerFields: headers
            ))
            return APIRoutes.isReady(body: Data(body.utf8), response: response)
        }

        #expect(try ready("ready\n"))
        #expect(try !ready("ready", status: 503))
        #expect(try !ready("<html>ready</html>"))
        #expect(try !ready("ready", headers: ["CF-Cache-Status": "HIT"]))
        #expect(try !ready("ready", headers: ["Age": "17"]))
    }

    @Test func retriesAReadOnAnotherOriginWithTheSameSession() async throws {
        let client = makeClient()
        #expect(try await client.weightRepository.weights().isEmpty)
        #expect(RouteURLProtocol.observed() == [
            .init(host: "primary.test.invalid", method: "GET", userID: "existing-session"),
            .init(host: "reserve.test.invalid", method: "GET", userID: "existing-session"),
        ])
    }

    @Test func doesNotReplayWritesButSwitchesTheNextRequest() async throws {
        let client = makeClient()
        await #expect(throws: APIError.failed(status: 503, message: "")) {
            _ = try await client.weightRepository.saveWeight(kg: 72, date: "2026-12-04")
        }
        #expect(RouteURLProtocol.observed() == [
            .init(host: "primary.test.invalid", method: "POST", userID: "existing-session"),
        ])
        #expect(try await client.weightRepository.weights().isEmpty)
        #expect(RouteURLProtocol.observed().last ==
            .init(host: "reserve.test.invalid", method: "GET", userID: "existing-session"))
    }

    @Test func slowReadUsesStandbyAndPromotesItForNextRead() async throws {
        let client = makeClient(.stall)
        #expect(try await client.weightRepository.weights().isEmpty)
        #expect(try await client.weightRepository.weights().isEmpty)
        #expect(RouteURLProtocol.observed().map(\.host) == [
            "primary.test.invalid", "reserve.test.invalid", "reserve.test.invalid"
        ])
        #expect(RouteURLProtocol.timeouts.withLock { $0 } == [5, 5, 5])
    }

    @Test func fastReadUsesOnlyOneRequest() async throws {
        let client = makeClient(.success)
        #expect(try await client.weightRepository.weights().isEmpty)
        #expect(RouteURLProtocol.observed().count == 1)
    }

    @Test func cancelledReadDoesNotLaunchBackup() async throws {
        let client = makeClient(.stall)
        let task = Task { try await client.weightRepository.weights() }
        for _ in 0..<100 {
            if !RouteURLProtocol.observed().isEmpty { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        task.cancel()
        guard case .failure = await task.result else {
            Issue.record("Cancelled read succeeded")
            return
        }
        #expect(RouteURLProtocol.observed().count == 1)
    }

    @Test func expiredSelectionIsUsableWhileNewProbesRun() async throws {
        let preferred = Mutex(primary)
        let routes = APIRoutes(origins: [reserve, primary], lifetime: .milliseconds(40)) { origin in
            let winner = preferred.withLock { $0 }
            if winner.host == "reserve.test.invalid" { try? await Task.sleep(for: .milliseconds(80)) }
            return winner == origin
        }
        #expect(try await routes.origin() == primary)
        preferred.withLock { $0 = reserve }
        try await Task.sleep(for: .milliseconds(70))
        #expect(try await routes.origin() == primary)
        #expect(try await routes.origin(excluding: primary) == reserve)
    }

    @Test func simultaneousReadsShareReadyChecks() async throws {
        let probes = Mutex(0)
        let routes = APIRoutes(origins: [primary, reserve]) { _ in
            probes.withLock { $0 += 1 }
            return true
        }
        async let a = routes.origin()
        async let b = routes.origin()
        let (first, second) = try await (a, b)
        #expect(first == second)
        let standby = try await routes.origin(excluding: first)
        #expect(standby != first)
        #expect(probes.withLock { $0 } == 2)
    }

    private func makeClient(_ mode: RouteURLProtocol.Mode = .failure) -> APIClient {
        RouteURLProtocol.mode.withLock { $0 = mode }
        RouteURLProtocol.timeouts.withLock { $0.removeAll() }
        RouteURLProtocol.requests.withLock { $0.removeAll() }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RouteURLProtocol.self]
        let routes = APIRoutes(origins: [primary, reserve]) { origin in
            if origin.host == "reserve.test.invalid" {
                do { try await Task.sleep(for: .milliseconds(50)) }
                catch { return false }
            }
            return true
        }
        return APIClient(userID: "existing-session", session: URLSession(configuration: configuration), routes: routes)
    }
}

private final class RouteURLProtocol: URLProtocol, @unchecked Sendable {
    struct Request: Equatable, Sendable {
        let host: String
        let method: String
        let userID: String?
    }

    enum Mode: Sendable { case failure, success, stall }
    static let mode = Mutex(Mode.failure)
    static let timeouts = Mutex<[TimeInterval]>([])
    static let requests = Mutex<[Request]>([])
    static func observed() -> [Request] { requests.withLock { $0 } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        let host = url.host!
        Self.requests.withLock {
            $0.append(Request(host: host, method: request.httpMethod!, userID: request.value(forHTTPHeaderField: "x-user-id")))
        }
        Self.timeouts.withLock { $0.append(request.timeoutInterval) }
        let mode = Self.mode.withLock { $0 }
        if host == "primary.test.invalid", mode == .stall { return }
        let succeeds = host == "reserve.test.invalid" || mode == .success
        let response = HTTPURLResponse(url: url, statusCode: succeeds ? 200 : 503, httpVersion: nil, headerFields: [:])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data((succeeds ? #"{"weights":[]}"# : "{}").utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite struct ConnectionRegionTests {
    @Test func visibleRoutes() {
        let regions = ConnectionRegion.allCases
        #expect(regions.map(\.title) == ["Россия", "Амстердам", "Казахстан", "Цюрих"])
        for region in regions {
            let prefix = "https://api-\(region.rawValue)"
            #expect(region.origins.map(\.absoluteString) == [
                "\(prefix).expotion.tech", "\(prefix)-cf.expotion.tech"
            ])
        }
    }

    @Test func connectionErrorsOnly() {
        #expect(ConnectionRegion.needsCheck(APIError.noReadyRoute))
        #expect(ConnectionRegion.needsCheck(URLError(.notConnectedToInternet)))
        #expect(!ConnectionRegion.needsCheck(URLError(.cancelled)))
        #expect(!ConnectionRegion.needsCheck(CancellationError()))
    }
}
