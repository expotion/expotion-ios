import Foundation
import Testing
@testable import ExpCalc

private actor TrainingTransport: HTTPTransport {
    private var consentId: UUID?
    private var revision = 0
    private var available = true
    private var online = true
    private var loseResponse = false
    private var rejection: String?
    private let version = "voice-training-v1"
    private(set) var submissions: [UUID] = []
    private(set) var grants = 0
    var enabled: Bool { consentId != nil }

    func setAvailable(_ value: Bool) { available = value }
    func setOnline(_ value: Bool) { online = value }
    func rejectNext(_ reason: String) { rejection = reason }
    func loseNextResponse() { loseResponse = true }
    func grantElsewhere() { consentId = UUID() }
    func revoke() {
        consentId = nil
        revision += 1
    }

    func data(for request: APIRequest) async throws -> Data {
        guard online else { throw URLError(.notConnectedToInternet) }
        if request.method == "POST" {
            #expect(request.path == "voice-training/samples")
            #expect(available)
            #expect(enabled)
            let body = try #require(request.body)
            let fields = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let id = try #require((fields["requestId"] as? String).flatMap(UUID.init(uuidString:)))
            #expect((fields["consentId"] as? String).flatMap(UUID.init(uuidString:)) == consentId)
            #expect(fields["version"] as? String == version)
            #expect(fields["transcript"] as? String == "рис 100 г")
            #expect(["local", "luna"].contains(fields["source"] as? String ?? ""))
            #expect((fields["items"] as? [Any])?.count == 1)
            #expect(fields["confirmed"] is [Any])
            #expect(fields.count == 7)
            if let reason = rejection {
                rejection = nil
                throw APIError.failed(status: 409, message: reason)
            }
            submissions.append(id)
            if loseResponse {
                loseResponse = false
                throw URLError(.networkConnectionLost)
            }
            return Data(#"{"accepted":true}"#.utf8)
        }
        #expect(request.path == "voice-training")
        if request.method == "PUT" {
            #expect(available)
            let data = try #require(request.body)
            let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(fields["version"] as? String == version)
            #expect(fields["enabled"] as? Bool == true)
            #expect(fields["revision"] as? Int == revision)
            grants += 1
            consentId = UUID()
        }
        if request.method == "DELETE" {
            #expect(request.trainingRevision == revision)
            revoke()
        }
        var result: [String: Any] = [
            "available": available, "enabled": enabled, "version": version, "revision": revision
        ]
        result["consentId"] = consentId?.uuidString
        return try JSONSerialization.data(withJSONObject: result)
    }
}

@MainActor
private struct TrainingFixture {
    let scope = UUID().uuidString
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let transport = TrainingTransport()
    let defaults: UserDefaults
    let sample = TrainingExample(requestId: UUID(), transcript: "рис 100 г", items: [
        VoiceMealItem(name: "рис", grams: 100, cookingMethod: nil, quantity: nil, unit: nil)
    ])

    init() throws { defaults = try #require(UserDefaults(suiteName: scope)) }
    var queue: TrainingOutbox { TrainingOutbox(scope: scope, root: root) }
    func makeDelivery() -> TrainingDelivery {
        let remote = VoiceMealRemote(http: HTTPClient(transport: transport, connection: nil, replaying: false))
        return TrainingDelivery(scope: scope, defaults: defaults, remote: remote, root: root)
    }

    func clean() {
        defaults.removePersistentDomain(forName: scope)
        try? FileManager.default.removeItem(at: root)
    }
}

@MainActor
struct TrainingPermissionTests {
    @Test func oldConsentDoesNotAuthorizeTraining() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let api = APIClient(context: RepositoryContext(session: HTTPSession(), connection: nil))
        AccountSettings(api: api, defaults: defaults).setAISharing(true)
        let restored = AccountSettings(api: api, defaults: defaults)
        #expect(restored.aiSharingAllowed)
        #expect(!restored.trainingAllowed)
    }

    @Test func unavailableCollectionPersistsUntilRelaunch() async throws {
        let f = try TrainingFixture()
        defer { f.clean() }
        await f.transport.setAvailable(false)
        let delivery = f.makeDelivery()
        _ = await delivery.decide(true)
        #expect(delivery.allowed)
        delivery.enqueue(f.sample)
        await delivery.sync()
        #expect(try f.queue.pending().count == 1)
        #expect(await f.transport.submissions.isEmpty)
        await f.transport.setAvailable(true)
        let restored = f.makeDelivery()
        #expect(restored.allowed)
        await restored.sync()
        #expect(await f.transport.submissions == [f.sample.requestId])
        #expect(try f.queue.pending().isEmpty)
    }

    @Test func offlineRevocationPurgesAndPropagatesAfterRestart() async throws {
        let f = try TrainingFixture()
        defer { f.clean() }
        let delivery = f.makeDelivery()
        _ = await delivery.decide(true)
        await delivery.sync()
        #expect(await f.transport.enabled)
        delivery.enqueue(f.sample)
        #expect(try f.queue.pending().count == 1)
        await f.transport.setOnline(false)
        _ = await delivery.decide(false)
        #expect(!delivery.allowed)
        delivery.enqueue(f.sample)
        #expect(try f.queue.pending().isEmpty)
        let restored = f.makeDelivery()
        await f.transport.setOnline(true)
        await restored.sync()
        #expect(!restored.allowed)
        #expect(await f.transport.enabled == false)
        #expect(await f.transport.submissions.isEmpty)
    }

    @Test func staleAndUnstampedFilesCannotUseRenewedConsent() async throws {
        let f = try TrainingFixture()
        defer { f.clean() }
        let delivery = f.makeDelivery()
        _ = await delivery.decide(true)
        delivery.enqueue(f.sample)
        let previous = try #require(f.queue.pending().first)
        #expect(previous.consentEpoch != nil)
        #expect(previous.consentEpoch == delivery.consentEpoch)
        _ = await delivery.decide(false)
        _ = await delivery.decide(true)
        #expect(previous.consentEpoch != delivery.consentEpoch)
        delivery.enqueue(previous)
        #expect(try f.queue.pending().isEmpty)

        // Simulate files left over from a failed purge and an older app version.
        try f.queue.save(previous)
        let unstamped = TrainingExample(requestId: UUID(), transcript: f.sample.transcript, items: f.sample.items)
        try f.queue.save(unstamped)
        let fresh = TrainingExample(requestId: UUID(), transcript: f.sample.transcript, items: f.sample.items)
        delivery.enqueue(fresh)
        await f.makeDelivery().sync()
        #expect(await f.transport.submissions == [fresh.requestId])
        #expect(try f.queue.pending().isEmpty)
    }

    @Test func localCleanupFailureDoesNotBlockServerRevocation() async throws {
        let f = try TrainingFixture()
        defer { f.clean() }
        _ = await f.makeDelivery().decide(true)
        #expect(await f.transport.enabled)
        try FileManager.default.createDirectory(at: f.root, withIntermediateDirectories: true)
        let invalid = f.root.appending(path: String(repeating: "a", count: 300))
        let broken = TrainingOutbox(scope: f.scope, root: invalid)
        #expect(throws: (any Error).self) { try broken.clear() }
        let remote = VoiceMealRemote(http: HTTPClient(transport: f.transport, connection: nil, replaying: false))
        let delivery = TrainingDelivery(scope: f.scope, defaults: f.defaults, remote: remote, root: invalid)
        _ = await delivery.decide(false)
        #expect(!delivery.allowed)
        #expect(await f.transport.enabled == false)
        #expect(await f.transport.submissions.isEmpty)
    }

    @Test func remoteRevocationInvalidatesQueuedExamples() async throws {
        let f = try TrainingFixture()
        defer { f.clean() }
        let delivery = f.makeDelivery()
        _ = await delivery.decide(true)
        await delivery.sync()
        delivery.enqueue(f.sample)
        #expect(try f.queue.pending().count == 1)
        await f.transport.revoke()
        await delivery.sync()
        #expect(!delivery.allowed)
        #expect(await f.transport.grants == 1)
        #expect(await f.transport.submissions.isEmpty)
        #expect(try f.queue.pending().isEmpty)
    }

    @Test func staleOfflineDecisionCannotGrantAfterRevisionChanges() async throws {
        let f = try TrainingFixture()
        defer { f.clean() }
        let delivery = f.makeDelivery()
        await f.transport.setOnline(false)
        _ = await delivery.decide(true)
        delivery.enqueue(f.sample)
        #expect(try f.queue.pending().count == 1)
        await f.transport.revoke()
        await f.transport.setOnline(true)
        let restored = f.makeDelivery()
        await restored.sync()
        #expect(!restored.allowed)
        #expect(await f.transport.grants == 0)
        #expect(await f.transport.submissions.isEmpty)
        #expect(try f.queue.pending().isEmpty)
    }

    @Test func lostResponseRetriesSameRequestUntilAccepted() async throws {
        let f = try TrainingFixture()
        defer { f.clean() }
        let delivery = f.makeDelivery()
        _ = await delivery.decide(true)
        await delivery.sync()
        delivery.enqueue(f.sample)
        await f.transport.loseNextResponse()
        await delivery.sync()
        #expect(try f.queue.pending().count == 1)
        let restored = f.makeDelivery()
        await restored.sync()
        await restored.sync()
        #expect(await f.transport.submissions == [f.sample.requestId, f.sample.requestId])
        #expect(try f.queue.pending().isEmpty)
    }

    @Test func lateReceiptDoesNotEraseNewCorrections() async throws {
        let f = try TrainingFixture()
        defer { f.clean() }
        let delivery = f.makeDelivery()
        _ = await delivery.decide(true)
        delivery.enqueue(f.sample)
        let sent = try #require(f.queue.pending().first)
        var updated = f.sample
        updated.confirmed = [.init(name: "рис", grams: 97)]
        delivery.enqueue(updated)
        try f.queue.removeIfUnchanged(sent)
        #expect(try f.queue.pending().first?.confirmed.first?.grams == 97)
        await delivery.sync()
        #expect(try f.queue.pending().isEmpty)
        _ = await delivery.decide(false)
        #expect(await delivery.decide(true))
        #expect(await f.transport.grants == 2)
    }

    @Test func conflictDropsOnlyOneRequest() async throws {
        let f = try TrainingFixture()
        defer { f.clean() }
        let delivery = f.makeDelivery()
        _ = await delivery.decide(true)
        delivery.enqueue(f.sample)
        await f.transport.rejectNext("conflict")
        await delivery.sync()
        #expect(delivery.allowed)
        #expect(try f.queue.pending().isEmpty)
        #expect(await f.transport.submissions.isEmpty)
    }

    @Test func newRemoteGrantCannotAdoptOfflineQueueAfterRevocation() async throws {
        let f = try TrainingFixture()
        defer { f.clean() }
        let delivery = f.makeDelivery()
        await f.transport.setOnline(false)
        _ = await delivery.decide(true)
        delivery.enqueue(f.sample)
        await f.transport.revoke()
        await f.transport.grantElsewhere()
        await f.transport.setOnline(true)
        await delivery.sync()
        #expect(try f.queue.pending().isEmpty)
        #expect(await f.transport.submissions.isEmpty)
        #expect(!delivery.allowed)
    }
}
