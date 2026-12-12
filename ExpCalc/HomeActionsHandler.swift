import notify
import ActivityKit
import BackgroundTasks
import Foundation
import WidgetKit
import UIKit

@MainActor
enum HomeActionsHandler {
    private static var activeUser: String? {
        DiarySession.storedAuth()?.user.id
    }

    private static func context(day: Date, session: String) -> (String, HomeData)? {
        guard Calendar.current.isDateInToday(day),
              let userID = activeUser, !userID.isEmpty,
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

    // Persist the desired state and the checkmark together. A suspended app
    // resumes the idempotent PUT before accepting a new server snapshot.
    private(set) static var completionRevision = 0
    private static var workers: [UUID: Task<Void, Never>] = [:]
    private static var surfaceUpdate: Task<Void, Never>?

    private static var notificationToken: Int32 = 0

    static func registerRoutineSync() {
        notify_register_dispatch(RoutineInbox.identifier, &notificationToken, .main) { _ in
            Task { @MainActor in await flushMarks(userID: activeUser) }
        }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: RoutineInbox.identifier, using: .main) { task in
            let worker = Task { @MainActor in
                await flushMarks(userID: activeUser)
                task.setTaskCompleted(success: !Task.isCancelled && HomeData.load()?.pendingMarks == nil)
            }
            task.expirationHandler = { worker.cancel() }
        }
    }

    private static func start(_ token: UUID, userID: String, session: UUID) {
        guard workers[token] == nil else { return }
        let background = UIApplication.shared.beginBackgroundTask(withName: "Routine completion") {
            workers[token]?.cancel()
        }
        workers[token] = Task {
            defer {
                workers[token] = nil
                if background != .invalid { UIApplication.shared.endBackgroundTask(background) }
            }
            // Combine rapid taps before sending the final state.
            try? await Task.sleep(for: .milliseconds(120))
            while !Task.isCancelled, activeUser == userID, let home = HomeData.load(), home.sessionID == session,
                  let mark = home.pendingMarks?.first(where: { $0.token == token }) {
                var confirmed = mark.confirmed
                do {
                    guard let auth = DiarySession.storedAuth(), auth.user.id == userID else { return }
                    try await APIClient().authenticated(auth).setRoutineCompletion(
                        id: mark.id, date: mark.date, completed: mark.desired, timeout: 7
                    )
                    confirmed = mark.desired
                } catch APIError.failed(let status, _) where (400..<500).contains(status) && status != 401 && status != 408 && status != 429 {
                    // A permanent rejection rolls back only this version.
                } catch {
                    RoutineInbox.schedule()
                    return
                }
                guard var current = HomeData.load(), current.sessionID == session,
                      var edits = current.pendingMarks,
                      let i = edits.firstIndex(where: { $0.token == token }) else { return }
                if edits[i].desired != mark.desired {
                    edits[i].confirmed = confirmed
                    current.pendingMarks = edits
                    HomeData.save(current)
                    continue
                }
                edits.remove(at: i)
                current.pendingMarks = edits.isEmpty ? nil : edits
                if confirmed != mark.desired, DiaryDay.key(current.day) == mark.date,
                   let index = current.tasks.firstIndex(where: { $0.id == mark.id }) {
                    current.tasks[index].completed = confirmed
                    publish(current)
                    WidgetCenter.shared.reloadTimelines(ofKind: "expotion.home.day")
                } else {
                    HomeData.save(current)
                }
                return
            }
        }
    }

    static func pending(for userID: String) -> [PendingMark]? {
        userID == activeUser ? HomeData.load()?.pendingMarks : nil
    }

    static func flushMarks(userID: String?) async {
        guard let userID, !userID.isEmpty, userID == activeUser else { return }
        try? RoutineInbox.shared?.drain(save: publish)
        guard let home = HomeData.load(), let marks = home.pendingMarks else { return }
        for mark in marks { start(mark.token, userID: userID, session: home.sessionID) }
        for mark in marks { await workers[mark.token]?.value }
    }

    private static func publish(_ home: HomeData) {
        completionRevision &+= 1
        HomeData.save(home)
        guard var snapshot = NutritionSurfaceStore.load(), Calendar.current.isDateInToday(snapshot.day) else { return }
        snapshot.upcomingRoutines = home.tasks.lazy.filter { !$0.completed }.prefix(4).map(\.title)
        NutritionSurfaceStore.save(snapshot)
        // WidgetKit refreshes the tapped widget on return from perform().
        surfaceUpdate?.cancel()
        surfaceUpdate = Task {
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled, HomeData.load()?.sessionID == home.sessionID,
                  let latest = NutritionSurfaceStore.load(), latest.day == snapshot.day else { return }
            WidgetCenter.shared.reloadTimelines(ofKind: "expotion.lock.routine")
            for activity in Activity<NutritionActivityAttributes>.activities where activity.content.state.day == latest.day {
                guard !Task.isCancelled else { return }
                await activity.update(ActivityContent(state: latest, staleDate: activity.content.staleDate))
            }
        }
    }
}
