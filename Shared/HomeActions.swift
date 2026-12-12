import AppIntents
import Foundation

// Only the app process has access to the signed-in account and local water diary.
@available(iOS 27.0, *)
struct HomeDrinkIntent: AppIntent {
    static let title: LocalizedStringResource = "Добавить 250 мл воды"
    static var isDiscoverable: Bool { false }
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    @Parameter(title: "День") var day: Date
    @Parameter(title: "Сеанс") var session: String

    init() {}

    init(day: Date, sessionID: UUID) {
        self.day = day
        session = sessionID.uuidString
    }

    func perform() async throws -> some IntentResult {
        #if !EXPOTION_WIDGET
        try await HomeActionsHandler.addWater(day: day, session: session)
        #endif
        return .result()
    }
}

// This action updates the Live Activity as well. Run in the app process,
// which owns the signed-in account on both iOS 26 and 27.
struct HomeTaskIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Изменить отметку рутины"
    static var isDiscoverable: Bool { false }

    @Parameter(title: "День") var day: Date
    @Parameter(title: "Сеанс") var session: String
    @Parameter(title: "Задача") var taskID: String
    @Parameter(title: "Выполнено") var completed: Bool

    init() {}

    init(day: Date, id: String, completed: Bool, sessionID: UUID) {
        self.day = day
        session = sessionID.uuidString
        taskID = id
        self.completed = completed
    }

    func perform() async throws -> some IntentResult {
        #if EXPOTION_WIDGET
        // Never acknowledge a write in a process without account access.
        try Self.rejectExtensionExecution()
        #else
        try await HomeActionsHandler.markTask(day: day, session: session, id: taskID, completed: completed)
        #endif
        return .result()
    }

    #if EXPOTION_WIDGET
    private static func rejectExtensionExecution() throws { throw CancellationError() }
    #endif
}
