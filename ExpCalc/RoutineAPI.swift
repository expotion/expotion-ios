import Foundation

enum RoutineRecurrence: String, Codable, Sendable {
    case once
    case daily
}

struct RoutineItem: Codable, Hashable, Identifiable, Sendable {
    let id: String
    var title: String
    var completed: Bool
}

struct RoutineDay: Codable, Hashable, Identifiable, Sendable {
    var id: String { date }
    let date: String
    var items: [RoutineItem]
}

struct RoutineDraft: Codable, Sendable {
    let title: String
    let date: String
    let recurrence: RoutineRecurrence
    let weekdays: [Int]?

    private enum CodingKeys: String, CodingKey {
        case title, date, weekdays
        case recurrence = "repeat"
    }
}

struct RoutineCompletion: Codable, Sendable {
    let id: String
    let date: String
    let completed: Bool
}

struct RoutineRename: Codable, Sendable {
    let id: String
    let title: String
}
