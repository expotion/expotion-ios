import Foundation
import Observation

@MainActor @Observable
final class VoiceMealEditorModel {
    private let extractor: any VoiceFoodExtracting
    private let catalog: any VoiceCatalogReading
    private let writer: any VoiceMealWriting
    private let initialMeal: MealType?

    init(extractor: any VoiceFoodExtracting, catalog: any VoiceCatalogReading,
         writer: any VoiceMealWriting, initialMeal: MealType?) {
        self.extractor = extractor
        self.catalog = catalog
        self.writer = writer
        self.initialMeal = initialMeal
    }

    private(set) var recognitionRevision = 0
    var typedText = ""
    var parsing = false
    var usingVoice = false

    var chosenMeal: MealType?
    var transcript = ""
    var committedText = ""
    var transcriptChangedAt = ContinuousClock.now
    var reviewing = false
    var hasRecording = false
    var isDictating = false
    var rows: [VoiceRow] = []
    var saving = false
    var error: String?

    private var pendingRows: [VoiceRow] { rows.filter { !$0.saved } }
    func canSave(offline: Bool) -> Bool {
        !pendingRows.isEmpty && pendingRows.allSatisfy {
            $0.weight != nil && !$0.query.isEmpty && (!offline || $0.product != nil)
        } && !saving
    }

    func restart() {
        rows = []
        transcript = ""
        committedText = ""
        error = nil
        usingVoice = false
        reviewing = false
        hasRecording = false
        isDictating = false
    }

    func select(_ product: Product, id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].product = product
        rows[index].useEstimate = false
        rows[index].error = nil
    }

    func parseText() async {
        defer { parsing = false }
        error = nil
        let text = typedText.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            transcript = text
            try await recognize(nil)
        } catch {
            if !Task.isCancelled { self.error = ConnectionRegion.inlineMessage(for: error) }
        }
    }

    func updateTranscript(_ text: String, _ stableText: String, _ isFinal: Bool) {
        hasRecording = !isFinal || !text.isEmpty
        isDictating = !isFinal
        committedText = stableText
        if transcript != text {
            transcript = text
            transcriptChangedAt = .now
        }
        if text.isEmpty { rows = [] }
    }

    func previewProducts() async {
        var lastAttempt = ""
        var nextRequest = ContinuousClock.now
        while !Task.isCancelled, isDictating {
            do { try await Task.sleep(for: VoicePolicy.transcriptCheckInterval) }
            catch { return }

            // Use the latest phrase after a pause, or the stable prefix if speech continues.
            let settled = transcriptChangedAt.duration(to: .now) >= VoicePolicy.speechPause
            let draft = (settled ? transcript : committedText).trimmingCharacters(in: .whitespacesAndNewlines)
            guard .now >= nextRequest, !draft.isEmpty, draft != lastAttempt else { continue }
            lastAttempt = draft
            nextRequest = .now + VoicePolicy.minimumPreviewInterval
            do {
                let result = try await extractor.extract(.transcript(draft, partial: true))
                try Task.checkCancellation()
                guard isDictating, !transcript.isEmpty else { return }
                applyItems(result.items)
            } catch is CancellationError {
                return
            } catch {
                // Keep listening. A new phrase or the final pass can still succeed.
            }
        }
    }

    private func applyItems(_ items: [VoiceMealItem]) {
        rows = VoiceRow.merge(items, preserving: rows)
        recognitionRevision += 1
    }

    func recognize(_ data: Data?) async throws {
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let response: VoiceMeal
        if !text.isEmpty {
            response = try await extractor.extract(.transcript(text, partial: false))
        } else if let data {
            response = try await extractor.extract(.audio(data))
        } else {
            throw MealEntryError.emptyRecording
        }
        try Task.checkCancellation()
        transcript = response.transcript
        applyItems(response.items)
        guard !rows.isEmpty else { throw MealEntryError.emptyRecording }
        reviewing = true
    }

    func loadCandidates(id: UUID, query: String, debounce: Duration = VoicePolicy.reviewSearchDebounce) async {
        guard query.count >= VoiceProductMatcher.minimumQueryLength, let row = rows.first(where: { $0.id == id }),
              !row.saved, row.product == nil, row.searchedName != query else { return }
        do {
            try await Task.sleep(for: debounce)
            let products = try await catalog.candidates(for: query)
            try Task.checkCancellation()
            guard let index = rows.firstIndex(where: { $0.id == id }), rows[index].query == query else { return }
            rows[index].candidates = products
            rows[index].searchedName = query
            if rows[index].product == nil && !rows[index].useEstimate {
                rows[index].product = VoiceProductMatcher.bestMatch(products, query: query)
            }
        } catch {
            // Review remains available if the automatic catalog lookup fails.
        }
    }

    func loadServingDetails(id: UUID) async {
        guard let row = rows.first(where: { $0.id == id }),
              row.grams.isEmpty, row.spokenUnit != nil, row.servingWeight == nil,
              let product = row.product, product.externalSource == "yazio",
              let details = try? await catalog.servingDetails(id: product.id),
              !Task.isCancelled,
              let index = rows.firstIndex(where: { $0.id == id && $0.product?.id == product.id }),
              var current = rows[index].product else { return }
        current.serving = details.serving ?? current.serving
        current.servings = (current.servings ?? []) + (details.servings ?? [])
        rows[index].product = current
    }

    enum SaveResult {
        case pending
        case collected([(Product, Double)])
        case saved
    }

    func save(day: String, collecting: Bool, offline: Bool) async -> SaveResult {
        guard canSave(offline: offline) else { return .pending }
        saving = true
        error = nil
        defer { saving = false }
        let meal = chosenMeal ?? initialMeal ?? MealType.inferred(at: .now)
        chosenMeal = meal
        var collected: [(Product, Double)] = []
        for row in pendingRows {
            guard let index = rows.firstIndex(where: { $0.id == row.id }), let weight = row.weight else { continue }
            rows[index].error = nil
            do {
                let product = try await writer.resolve(product: rows[index].product, query: row.query)
                rows[index].product = product
                if collecting {
                    collected.append((product, weight))
                    continue
                }
                try await writer.record(product: product, grams: weight, day: day, meal: meal)
                rows[index].saved = true
            } catch {
                guard !ConnectionRegion.needsCheck(error) else { return .pending }
                rows[index].error = ConnectionRegion.inlineMessage(for: error)
            }
        }
        if collecting {
            if collected.count == rows.count && !collected.isEmpty { return .collected(collected) }
            error = "Проверь продукты с ошибками и повтори."
            return .pending
        }
        if pendingRows.isEmpty { return .saved }
        error = "Сохранено \(rows.count - pendingRows.count) из \(rows.count). Проверь ошибки и повтори."
        return .pending
    }
}
