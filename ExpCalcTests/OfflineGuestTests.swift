import Foundation
import Synchronization
import Testing
@testable import ExpCalc

@MainActor
@Suite(.serialized)
struct OfflineGuestTests {
    @Test func firstLaunchOfflinePersistsTheOwnerAndReplaysWeightOnceWithServerCredentials() async throws {
        let fixture = OfflineGuestFixture()
        defer { fixture.close() }
        let first = fixture.session()
        await first.start()
        let owner = try #require(first.userID)
        try #require(owner.hasPrefix("local:") && UUID(uuidString: String(owner.dropFirst(6))) != nil)
        let local = try #require(first.current)
        let token = try #require(try fixture.load()?.guestToken)
        #expect(first.account == nil)
        #expect(first.failure == nil)
        #expect(local.userID == owner)
        #expect(local.authRepository.userID == nil)
        #expect(await local.isOffline)
        #expect(await local.onlineOnly.isOffline)

        let weight = Weight(id: "offline-weight", kg: 73, date: "2026-12-24")
        let storage = OfflineMetrics(directory: fixture.directory)
        _ = try await storage.submit(.weight(weight), api: local)
        await storage.sync(api: local.onlineOnly)
        #expect(await storage.pendingCount(api: local) == 1)
        #expect(OfflineGuestProtocol.requests == [.guest])
        #expect(await first.resumeAfterConnectionFailure() == false)
        #expect(first.current?.userID == owner)

        let restarted = fixture.session()
        await restarted.start()
        let restored = try #require(restarted.current)
        #expect(restarted.userID == owner)
        #expect(restored.userID == owner)
        #expect(try fixture.load()?.guestToken == token)
        #expect(try fixture.load()?.auth == nil)
        let reopened = OfflineMetrics(directory: fixture.directory)
        #expect(try await reopened.weights(api: restored, timed: false, remote: nil) == [weight])
        let revision = restarted.revision
        OfflineGuestProtocol.mode.withLock { $0 = .online }
        try #require(await restarted.resumeAfterConnectionFailure())
        let online = try #require(restarted.current)
        #expect(restarted.revision != revision)
        #expect(restarted.userID == owner)
        #expect(online.userID == owner)
        #expect(online.authRepository.userID == "server-guest")
        #expect(await online.isOffline == false)
        #expect(try fixture.load()?.guestToken == token)
        #expect(try fixture.load()?.auth?.user.id == "server-guest")

        await reopened.sync(api: online.onlineOnly)
        await reopened.sync(api: online.onlineOnly)
        #expect(await reopened.pendingCount(api: online) == 0)
        let nextLaunch = fixture.session()
        await nextLaunch.start()
        let connected = try #require(nextLaunch.current)
        #expect(connected.userID == owner)
        #expect(connected.authRepository.userID == "server-guest")
        let saved = try await OfflineMetrics(directory: fixture.directory)
            .weights(api: connected, timed: false, remote: nil)
        #expect(saved == [Weight(id: "server-weight", kg: weight.kg, date: weight.date)])
        #expect(OfflineGuestProtocol.requests == [
            .guest, .guest, .guest, .guest,
            .init(path: "/api/weights", method: "POST", userID: "server-guest", authorization: "Bearer server-session"),
            .init(path: "/api/auth/session", method: "GET", userID: nil, authorization: "Bearer server-session")
        ])
    }

    @Test func localReadsAndForcedReplayCannotReachTheServerBeforeAuthentication() async throws {
        let fixture = OfflineGuestFixture()
        defer { fixture.close() }
        let session = fixture.session()
        await session.start()
        let local = try #require(session.current)
        let owner = try #require(local.userID)
        try #require(owner.hasPrefix("local:"))
        let cache = AccountStorage(userID: owner, environment: local.cacheEnvironment).file("diary", in: .cachesDirectory)
        try #require(!FileManager.default.fileExists(atPath: cache.path))
        defer { try? FileManager.default.removeItem(at: cache) }
        OfflineGuestProtocol.mode.withLock { $0 = .online }
        #expect(try await local.productRepository.searchProducts(query: "яблоко").isEmpty)
        #expect(try await local.goalsRepository.goals(date: "2026-12-24").daily == .standard)
        #expect(try await local.onlineOnly.goalsRepository.goals(date: "2026-12-25").daily == .standard)
        await #expect(throws: APIError.noReadyRoute) {
            _ = try await local.onlineOnly.productRepository.searchProducts(query: "яблоко")
        }
        await #expect(throws: APIError.noReadyRoute) {
            _ = try await local.onlineOnly.authRepository.currentUser()
        }
        #expect(OfflineGuestProtocol.requests == [.guest])
    }

    @Test func guestConflictRequiresRecoveryInsteadOfCreatingAnotherDiary() async throws {
        let fixture = OfflineGuestFixture()
        defer { fixture.close() }
        OfflineGuestProtocol.mode.withLock { $0 = .conflict }
        let session = fixture.session()
        await session.start()
        #expect(session.recovery)
        #expect(session.current == nil)
        #expect(session.userID == nil)
        #expect(try fixture.load()?.guestStorageID == nil)
        #expect(OfflineGuestProtocol.requests == [.guest])
    }

    @Test func failedPersistenceNeverExposesAnUnrecoverableOwnerOrNewCredentials() async throws {
        let fixture = OfflineGuestFixture()
        defer { fixture.close() }
        fixture.rejectSave = { $0.guestStorageID != nil }
        let session = fixture.session()
        await session.start()
        #expect(session.failure != nil)
        #expect(session.current == nil)
        #expect(try fixture.load()?.guestStorageID == nil)
        let token = try #require(try fixture.load()?.guestToken)
        fixture.rejectSave = { $0.auth != nil }
        await session.start()
        let owner = try #require(session.userID)
        OfflineGuestProtocol.mode.withLock { $0 = .online }
        #expect(await session.resumeAfterConnectionFailure() == false)
        #expect(session.current?.userID == owner)
        #expect(session.current?.authRepository.userID == nil)
        #expect(try fixture.load()?.auth == nil)
        #expect(try fixture.load()?.guestToken == token)
        fixture.rejectSave = { _ in false }
        #expect(await session.resumeAfterConnectionFailure())
        #expect(session.current?.userID == owner)
        #expect(session.current?.authRepository.userID == "server-guest")
    }
}

// Keep the same Codable boundary across launches without touching Keychain or standard defaults.
@MainActor
private final class OfflineGuestFixture: SessionPersisting, GuestDiaryTransferring {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let network: URLSession
    private var data: Data?
    var rejectSave: (StoredDiarySession) -> Bool = { _ in false }

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [OfflineGuestProtocol.self]
        network = URLSession(configuration: config)
    }

    func session() -> DiarySession {
        let http = HTTPSession(baseURL: URL(string: "https://fixture.invalid")!, session: network)
        let api = APIClient(context: RepositoryContext(session: http, connection: nil))
        return DiarySession(api: api, persistence: self, transfer: self)
    }

    func close() {
        network.invalidateAndCancel()
        OfflineGuestProtocol.mode.withLock { $0 = .offline }
        OfflineGuestProtocol.history.withLock { $0.removeAll() }
        try? FileManager.default.removeItem(at: directory)
    }

    func load() throws -> StoredDiarySession? {
        try data.map { try JSONDecoder().decode(StoredDiarySession.self, from: $0) }
    }

    func save(_ state: StoredDiarySession) throws {
        if rejectSave(state) { throw CocoaError(.fileWriteNoPermission) }
        data = try JSONEncoder().encode(state)
    }

    var legacyEmail: String? { nil }
    func loadChallenge() throws -> EmailChallenge? { nil }
    func saveChallenge(_ challenge: EmailChallenge) throws { Issue.record("Unexpected email login") }
    func clearChallenge() {}
    func clear() throws { data = nil }
    func forgetIdentity() {}
    func remember(_ user: User) {}
    func accountChanged(to user: User) -> Bool { false }
    func prepare(client: APIClient?, marksOwner: String?) async throws { Issue.record("Unexpected account transfer") }
    func merge(from source: String, to userID: String) throws { Issue.record("Guest registration must retain the local owner") }
    func resetSurfaces() {}
    func eraseDeletedAccount(userID: String) async throws { Issue.record("Unexpected account deletion") }
}

private final class OfflineGuestProtocol: URLProtocol, @unchecked Sendable {
    struct Request: Equatable, Sendable {
        let path: String
        let method: String
        let userID: String?
        let authorization: String?
        static let guest = Request(path: "/api/auth/guest", method: "POST", userID: nil, authorization: nil)
    }

    enum Mode: Sendable { case offline, conflict, online }
    static let mode = Mutex(Mode.offline)
    static let history = Mutex<[Request]>([])
    static var requests: [Request] { history.withLock { $0 } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let item = Request(path: url.path, method: request.httpMethod!,
                           userID: request.value(forHTTPHeaderField: "x-user-id"),
                           authorization: request.value(forHTTPHeaderField: "Authorization"))
        Self.history.withLock { $0.append(item) }
        let status: Int
        let body: String
        switch (Self.mode.withLock { $0 }, url.path) {
        case (.offline, _):
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        case (.conflict, "/api/auth/guest"):
            status = 409
            body = "{}"
        case (.online, "/api/auth/guest"), (.online, "/api/auth/session"):
            status = 200
            body = #"{"user":{"id":"server-guest","email":"guest@example.invalid"},"sessionToken":"server-session"}"#
        case (.online, "/api/weights"):
            status = 200
            body = #"{"weight":{"id":"server-weight","kg":73,"date":"2026-12-24"}}"#
        default:
            status = 404
            body = "{}"
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
