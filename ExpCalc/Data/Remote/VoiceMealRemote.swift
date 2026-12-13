import Foundation

struct VoiceMealRemote: Sendable {
    let http: HTTPClient
    private static let previewTimeout: TimeInterval = 12
    private static let transcriptTimeout: TimeInterval = 30
    private static let uploadTimeout: TimeInterval = 150
    private static let maximumAudioBytes = 15 * 1_024 * 1_024

    func parseVoiceMeal(transcript: String, partial: Bool, requestID: UUID? = nil) async throws -> VoiceMeal {
        let transcript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !transcript.isEmpty else { throw APIError.invalidRequest }
        struct Draft: Encodable {
            let transcript: String
            let partial: Bool
        }
        do {
            return try await http.send(
                "voice-meal", method: "POST", contentType: "application/json",
                body: JSONEncoder().encode(Draft(transcript: transcript, partial: partial)),
                timeout: partial ? Self.previewTimeout : Self.transcriptTimeout,
                voiceRequestID: partial ? nil : requestID
            )
        } catch {
            guard http.connection != nil, !Task.isCancelled, HTTPPolicy.needsCheck(error) else { throw error }
            return VoiceMeal.local(transcript)
        }
    }

    func confirm(sampleID: UUID, entryIDs: [String]) async {
        guard !entryIDs.isEmpty, entryIDs.allSatisfy({ !$0.isEmpty && !$0.hasPrefix("offline:") }) else { return }
        struct Confirmation: Encodable {
            let sampleId: String
            let entryIds: [String]
        }
        struct Result: Decodable { let confirmed: Bool }
        // Never enqueue or retry a diary write because annotation failed.
        let body = Confirmation(sampleId: sampleID.uuidString.lowercased(), entryIds: entryIDs)
        let client = HTTPClient(transport: http.transport, connection: nil, replaying: false)
        let _: Result? = try? await client.send(
            "voice-training", method: "POST", contentType: "application/json",
            body: JSONEncoder().encode(body), timeout: 4
        )
    }

    func parseVoiceMeal(
        audio: Data, filename: String = "meal.m4a", mimeType: String = "audio/mp4"
    ) async throws -> VoiceMeal {
        guard !audio.isEmpty else { throw APIError.invalidRequest }
        guard audio.count <= Self.maximumAudioBytes else {
            throw APIError.failed(status: 413, message: "Размер аудио превышает 15 МБ.")
        }
        let invalidHeaderCharacters = CharacterSet.newlines.union(CharacterSet(charactersIn: "\""))
        guard filename.rangeOfCharacter(from: invalidHeaderCharacters) == nil,
              mimeType.rangeOfCharacter(from: invalidHeaderCharacters) == nil else {
            throw APIError.invalidRequest
        }
        let boundary = UUID().uuidString
        var body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"audio\"; filename=\"\(filename)\"\r\nContent-Type: \(mimeType)\r\n\r\n".utf8)
        body.append(audio)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return try await http.send(
            "voice-meal", method: "POST", contentType: "multipart/form-data; boundary=\(boundary)",
            body: body, timeout: Self.uploadTimeout
        )
    }
}
