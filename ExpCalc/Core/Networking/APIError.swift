import Foundation

enum APIError: LocalizedError, Equatable, Sendable {
    case invalidRequest
    case invalidResponse
    case noReadyRoute
    case invalidProductNutrition
    case goalsNotSaved
    case failed(status: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .invalidRequest:
            L("Проверь введённые данные.")
        case .invalidResponse:
            L("Ответ сервера не удалось прочитать.")
        case .noReadyRoute:
            L("Сервер Expotion недоступен. Попробуй ещё раз.")
        case .invalidProductNutrition:
            L("На 100 г допустимо до %lld ккал и до %lld г каждого из БЖУ.", ProductLimits.maxCalories, ProductLimits.maxMacro)
        case .goalsNotSaved:
            L("Сервер не подтвердил новые значения. Попробуй сохранить ещё раз.")
        case let .failed(status, message):
            message.isEmpty ? L("Сервер вернул ошибку (%lld).", status) : message
        }
    }
}

struct EmailRateLimit: Error { let seconds: Int }
