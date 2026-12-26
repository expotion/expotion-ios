import Foundation

// Preserve the original Keychain payload and service names across app upgrades.
struct StoredDiarySession: Codable {
    // A diary created without connectivity keeps its disk namespace after registration.
    // The local identifier is never an authentication credential or request header.
    var guestStorageID: String?
    var storageID: String? { (guestToken == nil ? nil : guestStorageID) ?? auth?.user.id }
    var guestToken: String?
    var auth: AuthSession?
    var verifyingEmail: String?
    var telegramCode: String?
    var waterSource: String?
    // Persisted with a fresh guest after the server confirms deletion.
    var deletedOwner: String?

    static func newGuest() -> Self {
        var rng = SystemRandomNumberGenerator()
        let tokenBytes = 32
        let token = (0..<tokenBytes).map { _ in
            String(format: "%02x", UInt8.random(in: .min ... .max, using: &rng))
        }.joined()
        return Self(guestToken: token)
    }
}

@MainActor
protocol SessionPersisting {
    var legacyEmail: String? { get }
    func loadChallenge() throws -> EmailChallenge?
    func saveChallenge(_ challenge: EmailChallenge) throws
    func clearChallenge()
    func load() throws -> StoredDiarySession?
    func save(_ state: StoredDiarySession) throws
    func clear() throws
    func forgetIdentity()
    func remember(_ user: User)
    func accountChanged(to user: User) -> Bool
}

@MainActor
struct SessionPersistence: SessionPersisting {
    private let defaults: UserDefaults
    private let prefix: String
    private let vault: SessionVault
    private let pendingVault: SessionVault

    private static func namespace(_ production: Bool) -> String {
        production ? "expcalc.production" : "expcalc"
    }

    init(defaults: UserDefaults, production: Bool) {
        self.defaults = defaults
        prefix = Self.namespace(production)
        // A fresh install must never pick up a previous installation's guest.
        let key = prefix + ".installation"
        let installation = defaults.string(forKey: key) ?? UUID().uuidString
        defaults.set(installation, forKey: key)
        pendingVault = SessionVault(service: prefix + ".login." + installation)
        vault = SessionVault(service: prefix + ".session." + installation)
    }

    // Widget writes must never create a new installation or see a partial migration.
    static func storedAuth(defaults: UserDefaults, production: Bool) -> AuthSession? {
        storedSession(defaults: defaults, production: production)?.auth
    }

    static func storedSession(defaults: UserDefaults = .standard, production: Bool = APIClient.usesProductionRoutes) -> StoredDiarySession? {
        let prefix = namespace(production)
        guard let installation = defaults.string(forKey: prefix + ".installation"),
              let data = try? SessionVault(service: prefix + ".session." + installation).load(),
              let saved = try? JSONDecoder().decode(StoredDiarySession.self, from: data),
              saved.waterSource == nil, saved.telegramCode == nil else { return nil }
        return saved
    }

    var legacyEmail: String? {
        guard let id = defaults.string(forKey: prefix + ".userID"), !id.isEmpty else { return nil }
        return defaults.string(forKey: prefix + ".email") ?? ""
    }

    func loadChallenge() throws -> EmailChallenge? {
        guard let data = try pendingVault.load() else { return nil }
        return try? JSONDecoder().decode(EmailChallenge.self, from: data)
    }

    func saveChallenge(_ challenge: EmailChallenge) throws {
        try pendingVault.save(JSONEncoder().encode(challenge))
    }

    func clearChallenge() {
        try? pendingVault.clear()
    }

    func load() throws -> StoredDiarySession? {
        guard let data = try vault.load() else { return nil }
        return try JSONDecoder().decode(StoredDiarySession.self, from: data)
    }

    func save(_ state: StoredDiarySession) throws {
        try vault.save(JSONEncoder().encode(state))
    }

    func clear() throws {
        try vault.clear()
        forgetIdentity()
    }

    func forgetIdentity() {
        defaults.removeObject(forKey: prefix + ".userID")
        defaults.removeObject(forKey: prefix + ".email")
    }

    func remember(_ user: User) {
        defaults.set(user.email, forKey: prefix + ".email")
        defaults.set(user.id, forKey: prefix + ".userID")
    }

    func accountChanged(to user: User) -> Bool {
        defaults.string(forKey: prefix + ".userID") != user.id
    }
}
