import Foundation
import Synchronization
import Testing
@testable import ExpCalc

@Suite(.serialized) struct APIRoutesTests {
    private let primary = URL(string: "https://primary.test.invalid")!
    private let reserve = URL(string: "https://reserve.test.invalid")!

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
        #expect(try await client.weights().isEmpty)
        #expect(RouteURLProtocol.observed() == [
            .init(host: "primary.test.invalid", method: "GET", userID: "existing-session"),
            .init(host: "reserve.test.invalid", method: "GET", userID: "existing-session"),
        ])
    }

    @Test func doesNotReplayWritesButSwitchesTheNextRequest() async throws {
        let client = makeClient()
        await #expect(throws: APIError.failed(status: 503, message: "")) {
            _ = try await client.saveWeight(kg: 72, date: "2026-12-04")
        }
        #expect(RouteURLProtocol.observed() == [
            .init(host: "primary.test.invalid", method: "POST", userID: "existing-session"),
        ])
        #expect(try await client.weights().isEmpty)
        #expect(RouteURLProtocol.observed().last ==
            .init(host: "reserve.test.invalid", method: "GET", userID: "existing-session"))
    }

    private func makeClient() -> APIClient {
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
        let isReserve = host == "reserve.test.invalid"
        let response = HTTPURLResponse(url: url, statusCode: isReserve ? 200 : 503, httpVersion: nil, headerFields: [:])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data((isReserve ? #"{"weights":[]}"# : "{}").utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
