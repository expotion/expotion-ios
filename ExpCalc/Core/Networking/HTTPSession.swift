import Foundation

/// Owns identity, origin trust, request headers and URLSession configuration.
/// A new authenticated session retains the configured routes and URL protocol fixtures.
struct HTTPSession: Sendable {
    static let usesProductionRoutes = AppEnvironment.isProduction

    let userID: String?
    private(set) var guestStorageID: String?
    var storageID: String? { guestStorageID ?? userID }
    var isLocalOnly: Bool { guestStorageID != nil && bearer == nil }

    func offlineGuest(_ owner: String) -> Self {
        var local = HTTPSession(baseURL: cacheEnvironment == baseURL.absoluteString ? baseURL : nil, session: session, routes: routes)
        local.guestStorageID = owner
        return local
    }
    let baseURL: URL
    private let session: URLSession
    let cacheEnvironment: String
    let routes: APIRoutes?
    private var bearer: String?
    private var expired: (@Sendable () async -> Void)?
    static let development = URL(string: "https://1337.expotion.tech")!

    var managedConnection: Bool {
        if isLocalOnly { return true }
        #if DEBUG
        if baseURL.host == "fixture.invalid" && ProcessInfo.processInfo.arguments.contains(where: { ["-offlineDiaryFixture", "-recoverGuestFixture", "-recoverEntriesFixture"].contains($0) }) { return true }
        #endif
        guard cacheEnvironment == "development" || cacheEnvironment == "production" else { return false }
        if let routes { return routes === APIRoutes.production }
        return true
    }

    init(
        baseURL: URL? = nil,
        userID: String? = nil,
        session: URLSession = .shared,
        routes: APIRoutes? = nil
    ) {
        self.baseURL = baseURL ?? Self.development
        self.userID = userID
        cacheEnvironment = baseURL?.absoluteString ?? (Self.usesProductionRoutes ? "production" : "development")
        self.session = session
        self.routes = routes ?? (baseURL == nil && Self.usesProductionRoutes ? .production : nil)
    }

    func authenticated(_ auth: AuthSession, guestStorageID: String? = nil, expired: (@Sendable () async -> Void)? = nil) -> HTTPSession {
        var client = HTTPSession(baseURL: cacheEnvironment == baseURL.absoluteString ? baseURL : nil, userID: auth.user.id, session: session, routes: routes)
        client.guestStorageID = guestStorageID
        client.bearer = auth.sessionToken
        client.expired = expired
        return client
    }

    private func trusted(_ origin: URL) -> Bool {
        #if DEBUG
        if origin.absoluteString == "https://fixture.invalid", session.configuration.protocolClasses?.isEmpty == false {
            return true
        }
        #endif
        return Self.usesProductionRoutes ? APIRoutes.productionOrigins.contains(origin) : origin == Self.development
    }

    func execute(_ input: APIRequest, at origin: URL) async throws -> Data {
        guard !isLocalOnly else { throw APIError.noReadyRoute }
        let request = try buildRequest(input, at: origin)
        try Task.checkCancellation()
        if input.path == "voice-meal", input.method == "POST" {
            try await VoiceDailyQuota.consume()
        }
        let delegate = routes == nil && !input.isAuthentication && bearer == nil ? nil : APIRequestRedirectDelegate.shared
        let (data, response) = try await session.data(for: request, delegate: delegate)
        return try await HTTPResponseValidator.validate(
            data, response: response, isAuth: input.isAuthentication, expired: expired
        )
    }

    private func buildRequest(_ input: APIRequest, at origin: URL) throws -> URLRequest {
        let path = input.path
        let query = input.query
        let timeout = input.isRead ? min(input.timeout, HTTPPolicy.readTimeout) : input.timeout
        let endpoint = origin.appendingPathComponent("api").appendingPathComponent(path)
        guard var address = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw APIError.invalidRequest
        }
        if !query.isEmpty { address.queryItems = query }
        guard let url = address.url else { throw APIError.invalidRequest }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = input.method
        request.setValue(appUsesEnglish ? "en" : "ru", forHTTPHeaderField: "Accept-Language")
        let isAuth = input.isAuthentication
        if bearer != nil || isAuth {
            guard trusted(origin) else { throw APIError.invalidRequest }
            request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        }
        if let bearer, path != "auth/email/request", path != "auth/guest" {
            request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
        }
        if routes != nil || isAuth || bearer != nil { request.httpShouldHandleCookies = false }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !isAuth { request.setValue(userID, forHTTPHeaderField: "x-user-id") }
        if let contentType = input.contentType { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        if path == "voice-meal", input.method == "POST", let id = input.voiceRequestID {
            request.setValue(id.uuidString.lowercased(), forHTTPHeaderField: "X-Voice-Request-Id")
            if let userID = storageID, !userID.isEmpty,
               let consentID = TrainingDelivery.consentID(scope: cacheEnvironment + "." + userID) {
                request.setValue(consentID.uuidString.lowercased(), forHTTPHeaderField: "X-Voice-Consent-Id")
            }
        }
        if path == "voice-training", input.method == "DELETE", let revision = input.trainingRevision {
            request.setValue(String(revision), forHTTPHeaderField: "X-Voice-Consent-Revision")
        }
        request.httpBody = input.body
        return request
    }
}
