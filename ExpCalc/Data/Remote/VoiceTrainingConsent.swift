import Foundation

struct TrainingExample: Codable, Sendable {
    struct Confirmed: Codable, Sendable {
        let name: String
        let grams: Double
    }

    let requestId: UUID
    let transcript: String
    let items: [VoiceMealItem]
    var local = false
    var confirmed: [Confirmed] = []
    var generation = UUID()
    var consentEpoch: UUID?
}

struct VoiceTrainingConsent: Decodable, Sendable {
    static let current = "voice-training-v1"
    let available: Bool
    let enabled: Bool
    let version: String
    let revision: Int
    let consentId: UUID?

    struct Grant: Encodable {
        let enabled = true
        let version = VoiceTrainingConsent.current
        let revision: Int
    }
}

extension VoiceMealRemote {
    func trainingStatus(grant revision: Int? = nil) async throws -> VoiceTrainingConsent {
        let body = try revision.map { try JSONEncoder().encode(VoiceTrainingConsent.Grant(revision: $0)) }
        return try await http.send("voice-training", method: body == nil ? "GET" : "PUT",
                                   contentType: body == nil ? nil : "application/json", body: body, timeout: 4)
    }

    func revokeTraining(revision: Int) async throws -> Int {
        struct Receipt: Decodable { let enabled: Bool; let revision: Int? }
        let receipt: Receipt = try await http.send("voice-training", method: "DELETE", timeout: 4, trainingRevision: revision)
        guard !receipt.enabled else { throw APIError.invalidResponse }
        return receipt.revision ?? 0
    }

    func deliver(_ example: TrainingExample, consentID: UUID) async throws {
        struct Upload: Encodable {
            let version = VoiceTrainingConsent.current
            let consentId: String
            let requestId: String
            let source: String
            let transcript: String
            let items: [VoiceMealItem]
            let confirmed: [TrainingExample.Confirmed]
        }
        struct Receipt: Decodable { let accepted: Bool }
        let upload = Upload(consentId: consentID.uuidString.lowercased(),
                            requestId: example.requestId.uuidString.lowercased(),
                            source: example.local ? "local" : "luna", transcript: example.transcript,
                            items: example.items, confirmed: example.confirmed)
        let receipt: Receipt = try await http.send("voice-training/samples", method: "POST",
            contentType: "application/json", body: JSONEncoder().encode(upload), timeout: 5)
        guard receipt.accepted else { throw APIError.invalidResponse }
    }
}
