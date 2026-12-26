import Foundation

protocol HTTPTransport: Sendable {
    func data(for request: APIRequest) async throws -> Data
}

struct RoutedHTTPTransport: HTTPTransport {
    let session: HTTPSession

    func data(for input: APIRequest) async throws -> Data {
        guard !session.isLocalOnly else { throw APIError.noReadyRoute }
        @Sendable func request(_ origin: URL) async throws -> Data {
            try await session.execute(input, at: origin)
        }
        guard let routes = session.routes else { return try await request(session.baseURL) }
        let first = try await routes.origin()
        if input.isRead {
            return try await read(routes: routes, first: first, request: request)
        }
        // A write may have reached the server even when its response was lost.
        do {
            return try await request(first)
        } catch {
            if APIRoutes.shouldSwitch(after: error), !Task.isCancelled { await routes.failed(first) }
            throw error
        }
    }

    private func read(
        routes: APIRoutes, first: URL,
        request: @escaping @Sendable (URL) async throws -> Data
    ) async throws -> Data {
        enum Event: Sendable {
            case slow
            case success(URL, Data)
            case failed(URL, Error)
            case noAlternative
        }
        @Sendable func attempt(_ origin: URL) async -> Event {
            do { return .success(origin, try await request(origin)) }
            catch { return .failed(origin, error) }
        }

        return try await withThrowingTaskGroup(of: Event.self) { group in
            defer { group.cancelAll() }
            group.addTask { await attempt(first) }
            group.addTask {
                try await Task.sleep(for: HTTPPolicy.standbyDelay)
                return .slow
            }
            var startedBackup = false
            var backupUnavailable = false
            var failure: Error?
            while let event = try await group.next() {
                try Task.checkCancellation()
                switch event {
                case let .success(origin, data):
                    group.cancelAll()
                    if origin != first { await routes.prefer(origin) }
                    return data
                case let .failed(origin, error):
                    guard APIRoutes.shouldSwitch(after: error) else { throw error }
                    await routes.failed(origin)
                    if let failure { throw failure }
                    if backupUnavailable { throw error }
                    failure = error
                case .noAlternative:
                    if let failure { throw failure }
                    backupUnavailable = true
                case .slow:
                    break
                }
                if !startedBackup {
                    startedBackup = true
                    group.addTask {
                        guard let second = try? await routes.origin(excluding: first) else {
                            return .noAlternative
                        }
                        return await attempt(second)
                    }
                }
            }
            throw APIError.noReadyRoute
        }
    }
}
