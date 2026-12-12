import Foundation

enum VoiceFoodInput: Sendable {
    case transcript(String, partial: Bool)
    case audio(Data)
}

protocol VoiceFoodExtracting: Sendable {
    func extract(_ input: VoiceFoodInput) async throws -> VoiceMeal
}

/// The API adapter keeps the current transport's offline fallback for transcripts.
struct APIVoiceFoodExtractor: VoiceFoodExtracting {
    let api: APIClient

    func extract(_ input: VoiceFoodInput) async throws -> VoiceMeal {
        switch input {
        case let .transcript(text, partial):
            return try await api.parseVoiceMeal(transcript: text, partial: partial)
        case let .audio(data):
            return try await api.parseVoiceMeal(audio: data)
        }
    }
}
