import Foundation

protocol RoutineReading: Sendable {
    func routineDays(from: String, to: String) async throws -> [RoutineDay]
}

protocol RoutineManaging: RoutineReading {
    func createRoutine(title: String, date: String, recurrence: RoutineRecurrence, weekdays: [Int]?) async throws -> String
    func renameRoutine(id: String, title: String) async throws
    func archiveRoutine(id: String, date: String) async throws
    func markRoutine(id: String, date: String, completed: Bool) async throws
}

extension RoutineRepository: RoutineManaging {
    func markRoutine(id: String, date: String, completed: Bool) async throws {
        try await setRoutineCompletion(id: id, date: date, completed: completed)
    }
}
