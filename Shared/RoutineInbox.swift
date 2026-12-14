import BackgroundTasks
import Foundation

// The widget writes only desired states. The app owns the account and API.
struct RoutineInbox {
    static let identifier = NutritionSurfaceStore.group + ".routine-sync"
    static var shared: Self? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: NutritionSurfaceStore.group)
            .map { Self(directory: $0) }
    }
    let directory: URL

    private struct Batch: Codable {
        let session: UUID
        var edits: [PendingMark]
    }

    private var file: URL { directory.appendingPathComponent(AppEnvironment.key("routine-inbox.json")) }

    private func locked<T>(_ work: () throws -> T) throws -> T {
        let fd = open(directory.appendingPathComponent(AppEnvironment.key("routine-inbox.lock")).path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { flock(fd, LOCK_UN) }
        return try work()
    }

    private func batch(for home: HomeData) throws -> Batch {
        if FileManager.default.fileExists(atPath: file.path) {
            let saved = try JSONDecoder().decode(Batch.self, from: Data(contentsOf: file))
            if saved.session == home.sessionID { return saved }
        }
        return Batch(session: home.sessionID, edits: [])
    }

    static func dateKey(_ day: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    func toggle(day: Date, session: String, id: String, load: () -> HomeData? = HomeData.load) throws {
        try locked {
            guard let home = load(), home.sessionID.uuidString == session, home.rolled(to: .now).allowsRoutine,
                  Calendar.current.isDateInToday(day), Calendar.current.isDateInToday(home.day),
                  let task = home.tasks.first(where: { $0.id == id }) else { throw CancellationError() }
            let date = Self.dateKey(day)
            var batch = try batch(for: home)
            if let i = batch.edits.firstIndex(where: { $0.id == id && $0.date == date }) {
                batch.edits[i].desired.toggle()
            } else {
                batch.edits.append(PendingMark(id: id, date: date, confirmed: task.completed, desired: !task.completed))
            }
            try JSONEncoder().encode(batch).write(to: file, options: .atomic)
        }
    }

    func overlay(_ home: HomeData) -> HomeData {
        guard let edits = try? batch(for: home).edits, !edits.isEmpty else { return home }
        var result = home
        let date = Self.dateKey(home.day)
        for edit in edits where edit.date == date {
            if let i = result.tasks.firstIndex(where: { $0.id == edit.id }) {
                result.tasks[i].completed = edit.desired
            }
        }
        return result
    }

    // Only the app drains the inbox. Preserve the token of an in-flight PUT
    // so the worker sends the last tap after the prior response.
    func drain(load: () -> HomeData? = HomeData.load, save: (HomeData) -> Void) throws {
        try locked {
            guard var home = load() else { return }
            let edits = try batch(for: home).edits
            guard !edits.isEmpty else { return }
            var pending = home.pendingMarks ?? []
            for edit in edits {
                if let i = pending.firstIndex(where: { $0.id == edit.id && $0.date == edit.date }) {
                    pending[i].desired = edit.desired
                } else {
                    pending.append(edit)
                }
            }
            home.pendingMarks = pending
            save(overlay(home))
            try FileManager.default.removeItem(at: file)
        }
    }

    func clear() {
        try? locked { try FileManager.default.removeItem(at: file) }
    }

    static func schedule() {
        try? BGTaskScheduler.shared.submit(BGAppRefreshTaskRequest(identifier: identifier))
    }
}
