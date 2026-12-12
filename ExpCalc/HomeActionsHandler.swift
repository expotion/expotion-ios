import ActivityKit
import Foundation
import WidgetKit

@MainActor
enum HomeActionsHandler {
    private static func context(day: Date, session: String) -> (String, HomeData)? {
        let key = APIClient.usesProductionRoutes ? "expcalc.production.userID" : "expcalc.userID"
        guard Calendar.current.isDateInToday(day),
              let userID = UserDefaults.standard.string(forKey: key), !userID.isEmpty,
              let data = HomeData.load(), data.sessionID.uuidString == session else { return nil }
        return (userID, data.rolled(to: day))
    }

    static func addWater(day: Date, session: String) throws {
        guard let (userID, _) = context(day: day, session: session) else { return }
        let key = "expcalc.water.\(userID).entries.\(DiaryDay.key(day))"
        let defaults = UserDefaults.standard
        var entries = try defaults.data(forKey: key).map { try JSONDecoder().decode([WaterEntry].self, from: $0) } ?? []
        let time = Calendar.current.dateComponents([.hour, .minute], from: .now)
        guard let hour = time.hour, let minute = time.minute else { return }
        entries.append(WaterEntry(milliliters: 250, hour: hour, minute: minute))
        defaults.set(try JSONEncoder().encode(entries), forKey: key)
        NutritionSurfaces().refreshWater(userID: userID)
    }

    // A routine refresh can begin before the PUT and finish after it.
    private(set) static var completionRevision = 0

    // WidgetKit can execute the same rendered intent twice before its next timeline.
    // Order taps per task and read the last confirmed state after the preceding PUT.
    private static var pending: [String: Task<Void, Error>] = [:]

    static func toggleTask(day: Date, session: String, id: String) async throws {
        let previous = pending[id]
        let operation = Task {
            _ = await previous?.result
            try await applyToggle(day: day, session: session, id: id)
        }
        pending[id] = operation
        defer {
            if pending[id] == operation { pending[id] = nil }
        }
        try await operation.value
    }

    private static func applyToggle(day: Date, session: String, id: String) async throws {
        defer { WidgetCenter.shared.reloadAllTimelines() }
        guard let (userID, initial) = context(day: day, session: session),
              initial.expert, UserDefaults.standard.bool(forKey: "expcalc.proMode"),
              let task = initial.tasks.first(where: { $0.id == id }) else { throw CancellationError() }
        let completed = !task.completed

        try await APIClient(userID: userID).setRoutineCompletion(id: id, date: DiaryDay.key(day), completed: completed)

        // Never replace edits to other rows or a new user's snapshot after the network round trip.
        guard let (currentID, current) = context(day: day, session: session),
              currentID == userID, current.expert,
              let index = current.tasks.firstIndex(where: { $0.id == id }) else { return }
        var updated = current
        updated.tasks[index].completed = completed
        completionRevision &+= 1
        HomeData.save(updated)

        guard var snapshot = NutritionSurfaceStore.load(), Calendar.current.isDateInToday(snapshot.day) else { return }
        snapshot.upcomingRoutines = updated.tasks.lazy.filter { !$0.completed }.prefix(4).map { String($0.title.prefix(120)) }
        NutritionSurfaceStore.save(snapshot)
        for activity in Activity<NutritionActivityAttributes>.activities where activity.content.state.day == snapshot.day {
            guard context(day: day, session: session) != nil else { return }
            await activity.update(ActivityContent(state: snapshot, staleDate: activity.content.staleDate))
        }
    }
}
