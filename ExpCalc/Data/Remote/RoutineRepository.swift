import Foundation

struct RoutineRepository: Sendable {
    let context: RepositoryContext

    func remoteRoutineDays(from: String, to: String) async throws -> [RoutineDay] {
        let result: RoutineDaysEnvelope = try await context.http.send("routines", query: [
            .init(name: "from", value: from), .init(name: "to", value: to),
        ])
        return result.days
    }

    func routineDays(from: String, to: String) async throws -> [RoutineDay] {
        await HomeActionsHandler.flushMarks(userID: context.session.userID)
        let remote = try await context.metricRead { try await remoteRoutineDays(from: from, to: to) }
        guard let userID = context.session.userID else { return remote ?? [] }
        var days = try await OfflineMetrics.shared.days(api: context.storageClient, from: from, to: to, remote: remote)
        guard let edits = await HomeActionsHandler.pending(for: userID) else { return days }
        for edit in edits {
            if let d = days.firstIndex(where: { $0.date == edit.date }),
               let i = days[d].items.firstIndex(where: { $0.id == edit.id }) {
                days[d].items[i].completed = edit.desired
            }
        }
        return days
    }

    func createRoutine(
        title: String, date: String, recurrence: RoutineRecurrence, weekdays: [Int]? = nil
    ) async throws -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw APIError.invalidRequest }
        let draft = RoutineDraft(title: title, date: date, recurrence: recurrence, weekdays: weekdays)
        let change = MetricChange.create("offline-" + UUID().uuidString, draft)
        guard case .create(let id, _) = try await OfflineMetrics.shared.submit(change, api: context.storageClient)
        else { throw APIError.invalidResponse }
        return id
    }

    func setRoutineCompletion(id: String, date: String, completed: Bool, timeout: TimeInterval = HTTPPolicy.requestTimeout) async throws {
        _ = try await OfflineMetrics.shared.submit(.mark(id, date, completed), api: context.storageClient, timeout: timeout)
    }

    func renameRoutine(id: String, title: String) async throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw APIError.invalidRequest }
        _ = try await OfflineMetrics.shared.submit(.rename(id, title), api: context.storageClient)
    }

    func archiveRoutine(id: String, date: String) async throws {
        _ = try await OfflineMetrics.shared.submit(.archive(id, date), api: context.storageClient)
    }
}

private struct RoutineDaysEnvelope: Decodable { let days: [RoutineDay] }
