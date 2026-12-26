import Foundation

enum LiveSpeechRecognition {
    @MainActor
    static func transcribe(
        _ frames: AsyncStream<[Float]>,
        report: (String, String, Bool) -> Void
    ) async {
        // Audio keeps arriving while the model is prepared. The stream retains the start
        // of the utterance and the fallback recording is independent of recognition.
        let language = appUsesEnglish ? "en" : "ru"
        var recognizer = try? await TinyASRSession.prepare(language: language)
        var previousText = ""
        var previousCommitted = ""
        for await samples in frames {
            guard !Task.isCancelled else { return }
            if let current = recognizer {
                do {
                    let update = try await current.push(samples)
                    guard !Task.isCancelled else { return }
                    if update.text != previousText || update.committedText != previousCommitted {
                        previousText = update.text
                        previousCommitted = update.committedText
                        report(update.text, update.committedText, false)
                    }
                } catch {
                    recognizer = nil
                    report("", "", false)
                }
            }
        }
        guard !Task.isCancelled else { return }
        if let recognizer, let result = try? await recognizer.finish(),
           !Task.isCancelled {
            report(result.text, result.text, true)
        } else if !Task.isCancelled {
            report("", "", true)
        }
    }
}
