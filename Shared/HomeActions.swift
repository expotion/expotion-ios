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

@available(iOS 27.0, *)
struct HomeTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Изменить отметку рутины"
    static var isDiscoverable: Bool { false }
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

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
        #if !EXPOTION_WIDGET
        try await HomeActionsHandler.markTask(day: day, session: session, id: taskID, completed: completed)
        #endif
        return .result()
    }
}
