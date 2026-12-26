import Foundation

// Only these values cross the watch boundary. Product identifiers, authorization,
// account identifiers and training samples stay with the iPhone app.
struct WatchDay: Codable, Equatable, Sendable {
    let calories: Double
    let goal: Double
    let protein: Double
    let fat: Double
    let carbs: Double
    let proteinGoal: Double
    let fatGoal: Double
    let carbGoal: Double
}

enum WatchMeal: String, Codable, CaseIterable, Sendable {
    case breakfast, lunch, dinner, snack
}

struct WatchFood: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let name: String
    var grams: Double?
    let kcalPer100: Double?
    let saved: Bool
    var choiceID: UUID? = nil
    var query: String? = nil
}

/// IDs are scoped to one row of one dictation. The phone resolves them to catalog products.
struct WatchChoice: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let name: String
    let brand: String?
    let kcalPer100: Double
    let grams: Double?
    let servings: [WatchServing]
}

struct WatchServing: Codable, Hashable, Sendable {
    let name: String
    let grams: Double
}

struct WatchPortion: Codable, Equatable, Sendable {
    let id: UUID
    let grams: Double
    var choiceID: UUID? = nil
}

enum WatchIssue: String, Codable, Error, Sendable {
    case phone, consent, disabled, limit, tooMany, microphone, recording, empty
    case connection, expired, save, pendingReview, unknownSave, checkDiary, busy
}

enum WatchCommand: Codable, Equatable, Sendable {
    case today
    case begin
    case audio(offset: Int, bytes: Data)
    case finish(byteCount: Int)
    case status
    case search(revision: Int, rowID: UUID, query: String, keeping: UUID? = nil)
    case details(revision: Int, rowID: UUID, choiceID: UUID?)
    case save(revision: Int, meal: WatchMeal, portions: [WatchPortion])
    case cancel
}

struct WatchRequest: Codable, Equatable, Sendable {
    let id: UUID
    let command: WatchCommand
}

enum WatchReply: Codable, Equatable, Sendable {
    case today(WatchDay?)
    case listening(transcript: String)
    case working
    case review(revision: Int, meal: WatchMeal, rows: [WatchFood])
    case choices([WatchChoice])
    case details(WatchChoice)
    case saved(calories: Double)
    case failure(WatchIssue)
    case cancelled
}

enum WatchWire {
    // 16 kHz, mono, signed little-endian PCM. Use interactive messages only;
    // a pending file transfer could outlive both consent and the signed-in user.
    static let bytesPerSecond = 32_000
    static let maxSeconds = 45
    static let minBytes = bytesPerSecond / 2
    static let maxBytes = bytesPerSecond * maxSeconds
    static let packetBytes = 32_000
    static let maxMessage = 48 * 1024
    static let minimumQueryLength = 2
    static let maximumQueryLength = 120

    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(value)
        guard data.count <= maxMessage else { throw WatchIssue.connection }
        return data
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        guard !data.isEmpty, data.count <= maxMessage else { throw WatchIssue.connection }
        return try PropertyListDecoder().decode(type, from: data)
    }
}
