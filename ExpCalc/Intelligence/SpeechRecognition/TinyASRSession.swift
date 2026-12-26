import Foundation
internal import TinyASRC

struct TinyASRTranscript: Equatable, Sendable {
    let text: String
    let committedText: String
    let isFinal: Bool
}

actor TinyASRSession {
    private let model: TinyASRModel
    private var session: TinyASRSessionHandle?
    private var transcript = TinyASRTranscript(text: "", committedText: "", isFinal: false)
    private var committed: [TinyASREvent.Word] = []
    private var partial: [TinyASREvent.Word] = []

    static func warmUp() async throws {
        _ = try await TinyASRModelCache.shared.load()
    }

    static func prepare(language: String = "ru") async throws -> TinyASRSession {
        let model = try await TinyASRModelCache.shared.load()
        try Task.checkCancellation()
        return try TinyASRSession(model: model, language: language)
    }

    private init(model: TinyASRModel, language: String) throws {
        self.model = model
        let supportedLanguages = (0..<tinyasr_lang_count(model.pointer)).compactMap { index in
            tinyasr_lang(model.pointer, index).map { String(cString: $0) }
        }
        guard supportedLanguages.contains(language) else {
            throw TinyASRError.unsupportedLanguage
        }

        let pointer = language.withCString { code in
            tinyasr_session_new(model.pointer, code, code, nil, 0, 0)
        }
        guard let pointer else { throw TinyASRError.sessionCreation }
        session = TinyASRSessionHandle(pointer)
    }

    /// Call sequentially with successive 16 kHz mono samples in [-1, 1].
    func push(_ samples: [Float]) throws -> TinyASRTranscript {
        guard let session, !samples.isEmpty else { return transcript }
        try samples.withUnsafeBufferPointer { samples in
            try receive(tinyasr_session_push(session.pointer, samples.baseAddress, samples.count))
        }
        return snapshot(isFinal: false)
    }

    func finish() throws -> TinyASRTranscript {
        guard let session else { return transcript }
        defer { self.session = nil }
        try receive(tinyasr_session_finish(session.pointer))
        return snapshot(isFinal: true)
    }

    private func receive(_ json: UnsafePointer<CChar>?) throws {
        guard let json else { throw TinyASRError.recognition }
        let data = Data(bytes: json, count: strlen(json))
        let events = try JSONDecoder().decode([TinyASREvent].self, from: data)
        for event in events {
            switch event.type {
            case "commit":
                committed.append(contentsOf: event.words ?? [])
                partial = []
            case "replace":
                committed = event.words ?? []
                partial = []
            case "partial":
                partial = (event.open ?? []) + (event.tail ?? [])
            default:
                break
            }
        }
    }

    private func snapshot(isFinal: Bool) -> TinyASRTranscript {
        let committedText = committed.reduce(into: "") { text, word in
            text.append(word, joining: word.join == true)
        }
        let fullText = partial.reduce(into: committedText) { text, word in
            text.append(word, joining: word.join == true)
        }
        transcript = TinyASRTranscript(text: fullText, committedText: committedText, isFinal: isFinal)
        return transcript
    }
}

private extension String {
    mutating func append(_ word: TinyASREvent.Word, joining: Bool) {
        if !isEmpty && !joining {
            append(" ")
        }
        append(word.text)
    }
}

private struct TinyASREvent: Decodable {
    struct Word: Decodable {
        let text: String
        let join: Bool?
    }

    let type: String
    let words: [Word]?
    let open: [Word]?
    let tail: [Word]?
}

private final class TinyASRSessionHandle {
    let pointer: OpaquePointer

    init(_ pointer: OpaquePointer) {
        self.pointer = pointer
    }

    deinit {
        tinyasr_session_free(pointer)
    }
}

// tinyasr models are immutable after setup and can serve concurrent sessions.
private final class TinyASRModel: @unchecked Sendable {
    let pointer: OpaquePointer

    init() throws {
        guard
            let model = Bundle.main.url(forResource: "en-ru-uk", withExtension: "tzf", subdirectory: "TinyASRModels"),
            let vad = Bundle.main.url(forResource: "silero_vad", withExtension: "onnx", subdirectory: "TinyASRModels")
        else {
            throw TinyASRError.missingModels
        }

        let modelData = try Data(contentsOf: model, options: .mappedIfSafe)
        let vadData = try Data(contentsOf: vad, options: .mappedIfSafe)
        var error = [CChar](repeating: 0, count: 512)
        let loaded = modelData.withUnsafeBytes { modelBytes in
            vadData.withUnsafeBytes { vadBytes in
                tinyasr_load(
                    modelBytes.bindMemory(to: UInt8.self).baseAddress,
                    modelBytes.count,
                    vadBytes.bindMemory(to: UInt8.self).baseAddress,
                    vadBytes.count,
                    &error,
                    error.count
                )
            }
        }
        guard let loaded else {
            let message = String(decoding: error.prefix(while: { $0 != 0 }).map(UInt8.init(bitPattern:)), as: UTF8.self)
            throw TinyASRError.invalidModel(message)
        }

        expotion_tinyasr_configure_parallelism(loaded)
        pointer = loaded
    }

    deinit {
        tinyasr_free(pointer)
    }
}

private actor TinyASRModelCache {
    static let shared = TinyASRModelCache()
    private var loading: Task<TinyASRModel, Error>?

    func load() async throws -> TinyASRModel {
        if let loading { return try await loading.value }
        let task = Task.detached(priority: .userInitiated) { try TinyASRModel() }
        loading = task
        do {
            return try await task.value
        } catch {
            loading = nil
            throw error
        }
    }
}

private enum TinyASRError: LocalizedError {
    case missingModels
    case invalidModel(String)
    case unsupportedLanguage
    case sessionCreation
    case recognition

    var errorDescription: String? {
        switch self {
        case .missingModels: L("Модель распознавания речи не найдена.")
        case .invalidModel(let message): L("Не удалось загрузить модель речи. %@", message)
        case .unsupportedLanguage: L("Модель не поддерживает этот язык.")
        case .sessionCreation: L("Не удалось запустить распознавание речи.")
        case .recognition: L("Не удалось распознать запись.")
        }
    }
}
