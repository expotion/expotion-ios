import Foundation
import Synchronization
import Testing
@testable import ExpCalc

struct StartupBannerTests {
    private static func payload(html: String = "<b>Тест</b>", expiry: String = "2099-12-01T10:00:00.123Z") throws -> Data {
        try JSONEncoder().encode(["id": "test", "html": html, "expiresAt": expiry])
    }

    @Test func validatesExpiryAndUTF8Size() throws {
        let limit = String(repeating: "я", count: 32768)
        #expect(StartupBanner.decode(try Self.payload(html: limit))?.html == limit)
        #expect(StartupBanner.decode(try Self.payload(html: limit + "x")) == nil)
        #expect(StartupBanner.decode(try Self.payload(html: "  \n")) == nil)
        #expect(StartupBanner.decode(try Self.payload(expiry: "invalid")) == nil)
        #expect(StartupBanner.decode(try Self.payload(expiry: "2099-12-01T10:00:00Z"))?.id == "test")
        #expect(StartupBanner.decode(try Self.payload(expiry: "2001-01-01T00:00:00Z")) == nil)
        #expect(StartupBanner.decode(Data()) == nil)
    }

    @Test(arguments: [204, 302, 401, 404, 200])
    func disabledOrCachedDoesNotRetry(status: Int) async {
        let calls = Mutex(0)
        let result = await StartupBanner.fetch(routes: Self.routes()) { request in
            calls.withLock { $0 += 1 }
            let url = try #require(request.url)
            #expect(url.path == "/api/startup-banner")
            #expect(request.httpMethod == "GET")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            #expect(request.value(forHTTPHeaderField: "x-user-id") == nil)
            #expect(!request.httpShouldHandleCookies)
            #expect(request.cachePolicy == .reloadIgnoringLocalAndRemoteCacheData)
            let response = try #require(HTTPURLResponse(url: url, statusCode: status,
                                                       httpVersion: nil, headerFields: status == 200 ? ["Age": "15"] : nil))
            return (try Self.payload(), response)
        }
        #expect(result == nil)
        #expect(calls.withLock { $0 } == 1)
    }

    @Test func retriesAnotherHealthyOriginOnlyAfterFailure() async {
        let first = Mutex<URL?>(nil)
        let result = await StartupBanner.fetch(routes: Self.routes()) { request in
            let url = try #require(request.url)
            if let previous = first.withLock({ current in
                defer { current = url }
                return current
            }) {
                #expect(url.host != previous.host)
                return (try Self.payload(), try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
            }
            throw URLError(.timedOut)
        }
        #expect(result?.id == "test")
    }

    @Test func offline() async {
        let result = await StartupBanner.fetch(routes: nil) { _ in throw URLError(.notConnectedToInternet) }
        #expect(result == nil)
    }

    private static func routes() -> APIRoutes {
        APIRoutes(origins: [URL(string: "https://a.invalid")!, URL(string: "https://b.invalid")!]) { _ in true }
    }
}
