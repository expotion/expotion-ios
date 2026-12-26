import Foundation

enum HTTPResponseValidator {
    static func validate(
        _ data: Data, response: URLResponse, isAuth: Bool, expired: (@Sendable () async -> Void)?
    ) async throws -> Data {
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401, !isAuth { await expired?() }
            let failure = try? JSONDecoder().decode(ErrorEnvelope.self, from: data)
            if isAuth && http.statusCode == 426 {
                throw APIError.failed(status: 426, message: L("Обновите Expotion, чтобы войти по коду из письма."))
            }
            if isAuth && http.statusCode == 429 { throw EmailRateLimit(seconds: max(1, failure?.retryAfter ?? HTTPPolicy.defaultResendInterval)) }
            let message = failure?.error ?? ""
            throw APIError.failed(status: http.statusCode, message: message)
        }
        return data
    }
}

private struct ErrorEnvelope: Decodable { let error: String; let retryAfter: Int? }
