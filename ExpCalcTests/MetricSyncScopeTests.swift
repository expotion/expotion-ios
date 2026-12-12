import Foundation
import Testing
@testable import ExpCalc

struct MetricSyncScopeTests {
    private actor Remote: MetricSending, RoutineReconciliationReading {
        private(set) var requests: [String] = []

        func sendMetric(_ change: MetricChange, timeout: TimeInterval) async throws -> MetricChange {
            guard case .removeWeight(let id) = change else { throw APIError.invalidRequest }
            requests.append(id)
            if requests.count == 1 { throw URLError(.notConnectedToInternet) }
            return change
        }

        func remoteRoutineDays(from: String, to: String) async throws -> [RoutineDay] {
            Issue.record("Weight replay must not fetch routines")
            return []
        }
    }

    private struct Scope: MetricSyncScope {
        let userID: String?
        let cacheEnvironment = "fixture"
        let managedConnection = true
        let isOffline: Bool
        let metricRemote: Remote
        var routineRepository: Remote { metricRemote }
    }

    @Test func reconnectPreservesPendingChangesAcrossRestartAndIsolatesAccounts() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let remote = Remote()
        let offline = Scope(userID: "one", isOffline: true, metricRemote: remote)
        let online = Scope(userID: "one", isOffline: false, metricRemote: remote)
        let other = Scope(userID: "two", isOffline: false, metricRemote: remote)
        let store = OfflineMetrics(directory: directory)
        _ = try await store.submit(.removeWeight("first"), api: offline)
        _ = try await store.submit(.removeWeight("second"), api: offline)
        let reopened = OfflineMetrics(directory: directory)
        await reopened.sync(api: other)
        #expect(await remote.requests.isEmpty)
        await reopened.sync(api: online)
        #expect(await reopened.pendingCount(api: online) == 2)
        await reopened.sync(api: online)
        await reopened.sync(api: online)
        #expect(await reopened.pendingCount(api: online) == 0)
        #expect(await remote.requests == ["first", "first", "second"])
    }
}
