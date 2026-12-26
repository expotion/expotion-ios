import Foundation

/// Used only for managed routes. Fixtures and custom transports can omit this dependency.
struct HTTPConnectionEvents: Sendable {
    let isOffline: @MainActor @Sendable () -> Bool
    let failed: @MainActor @Sendable (APIRequest, String?) -> Void
    var owner: String? = nil

    func scoped(to owner: String?) -> Self {
        Self(isOffline: isOffline, failed: failed, owner: owner)
    }
}

/// Typed request/response boundary. The transport has no knowledge of the UI or offline queue.
struct HTTPClient: Sendable {
    let transport: any HTTPTransport
    let connection: HTTPConnectionEvents?
    let replaying: Bool

    func delete(_ path: String, id: String) async throws {
        let response: SuccessEnvelope = try await send(
            path, method: "DELETE", query: [.init(name: "id", value: id)]
        )
        guard response.success else { throw APIError.invalidResponse }
    }

    func sendJSON<Response: Decodable>(
        _ path: String, method: String, body: some Encodable
    ) async throws -> Response {
        try await send(path, method: method, contentType: "application/json", body: JSONEncoder().encode(body))
    }

    func send<Response: Decodable>(
        _ path: String,
        method: String = "GET",
        query: [URLQueryItem] = [],
        contentType: String? = nil,
        body: Data? = nil,
        timeout: TimeInterval = HTTPPolicy.requestTimeout,
        voiceRequestID: UUID? = nil,
        trainingRevision: Int? = nil
    ) async throws -> Response {
        let data = try await responseData(
            path, method: method, query: query, contentType: contentType, body: body, timeout: timeout,
            voiceRequestID: voiceRequestID, trainingRevision: trainingRevision
        )
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw APIError.invalidResponse
        }
    }

    func responseData(
        _ path: String,
        method: String,
        query: [URLQueryItem] = [],
        contentType: String? = nil,
        body: Data? = nil,
        timeout: TimeInterval = HTTPPolicy.requestTimeout,
        voiceRequestID: UUID? = nil,
        trainingRevision: Int? = nil
    ) async throws -> Data {
        let request = APIRequest(
            path: path, method: method, query: query, contentType: contentType, body: body, timeout: timeout,
            voiceRequestID: voiceRequestID, trainingRevision: trainingRevision
        )
        if let connection, !replaying, !request.isAuthentication, await connection.isOffline() {
            throw APIError.noReadyRoute
        }
        let data: Data
        do {
            data = try await transport.data(for: request)
        } catch {
            if let connection, !Task.isCancelled, HTTPPolicy.needsCheck(error) {
                await connection.failed(request, connection.owner)
            }
            throw error
        }
        return data
    }
}

private struct SuccessEnvelope: Decodable { let success: Bool }
