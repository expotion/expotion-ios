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
            "Проверь введённые данные."
        case .invalidResponse:
            "Ответ сервера не удалось прочитать."
        case .noReadyRoute:
            "Сервер Expotion недоступен. Попробуй ещё раз."
        case .invalidProductNutrition:
            "На 100 г допустимо до \(ProductLimits.maxCalories) ккал и до \(ProductLimits.maxMacro) г каждого из БЖУ."
        case .goalsNotSaved:
            "Сервер не подтвердил новые значения. Попробуй сохранить ещё раз."
        case let .failed(status, message):
            message.isEmpty ? "Сервер вернул ошибку (\(status))." : message
        }
    }
}

struct EmailRateLimit: Error { let seconds: Int }
