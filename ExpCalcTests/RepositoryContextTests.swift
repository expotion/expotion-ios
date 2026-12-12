import Foundation
import Testing
@testable import ExpCalc

struct RepositoryContextTests {
    private let events = HTTPConnectionEvents(isOffline: { true }, restored: {}, failed: {})

    @Test func offlineStateIsInjectedAndReplayBypassesIt() async {
        let session = HTTPSession(userID: "test")
        let client = APIClient(context: RepositoryContext(session: session, connection: events))
        #expect(await client.isOffline)
        #expect(await client.onlineOnly.isOffline == false)
    }

    @Test func customOriginIgnoresApplicationConnectivity() async throws {
        let url = try #require(URL(string: "https://fixture.invalid"))
        let context = RepositoryContext(session: HTTPSession(baseURL: url), connection: events)
        #expect(context.http.connection == nil)
    }
}
