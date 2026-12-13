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
    private var previous: [VoiceRow] = []
    private var removed: [String: Int] = [:]
    private var editedWeights: [UUID: String] = [:]
    var extracting = false
    var saving = false
    var error: String?

    private var pendingRows: [VoiceRow] { rows.filter { !$0.saved } }
    var canSave: Bool {
        !pendingRows.isEmpty && pendingRows.allSatisfy {
            $0.weight != nil && !$0.query.isEmpty && $0.product != nil
        } && !saving
    }

    func supplement() {
        previous = rows
        removed = [:]
        editedWeights = [:]
        typedText = ""
        transcript = ""
        committedText = ""
        error = nil
        hasRecording = false
        usingVoice = false
        reviewing = false
        isDictating = false
    }

    var showSkeleton: Bool {
        (isDictating || extracting || parsing) && rows.count == previous.count
    }

    var hasPrevious: Bool { !previous.isEmpty }

    func returnToReview() {
        rows = previous
        error = nil
        reviewing = true
    }

    func remove(_ row: VoiceRow) {
        if !reviewing && !previous.contains(where: { $0.id == row.id }) {
            removed[row.query.lowercased(), default: 0] += 1
        }
        previous.removeAll { $0.id == row.id }
        rows.removeAll { $0.id == row.id }
    }

    func setPortion(_ product: Product, grams: Double, id: UUID, meal: MealType) {
        select(product, id: id)
        guard let i = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[i].grams = VoiceRow.formatAmount(grams)
        editedWeights[id] = rows[i].grams
        chosenMeal = meal
    }

    func restart() {
        previous = []
        removed = [:]
        editedWeights = [:]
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
        if text.isEmpty { rows = previous }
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
        let kept = Set(previous.map(\.id))
        var counts = removed
        let visible = items.filter { item in
            let key = item.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard counts[key, default: 0] > 0 else { return true }
            counts[key, default: 0] -= 1
            return false
        }
        let base = rows.filter { kept.contains($0.id) }
        previous = base
        let merged = VoiceRow.merge(visible, preserving: rows.filter { !kept.contains($0.id) })
        rows = base + merged.map { item in
            var row = item
            if let grams = editedWeights[row.id] { row.grams = grams }
            return row
        }
        recognitionRevision += 1
    }

    func recognize(_ data: Data?) async throws {
        extracting = true
        isDictating = false
        defer { extracting = false }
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
            if rows[index].product == nil {
                rows[index].product = VoiceProductMatcher.bestMatch(products, query: query)
            }
        } catch {
            guard !Task.isCancelled, let index = rows.firstIndex(where: { $0.id == id && $0.query == query }) else { return }
            rows[index].searchedName = query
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

    func save(day: String, collecting: Bool) async -> SaveResult {
        guard canSave else { return .pending }
        saving = true
        error = nil
        defer { saving = false }
        let meal = chosenMeal ?? initialMeal ?? MealType.inferred(at: .now)
        chosenMeal = meal
        var collected: [(Product, Double)] = []
        for row in pendingRows {
            guard let index = rows.firstIndex(where: { $0.id == row.id }), let weight = row.weight, let selected = row.product else { continue }
            rows[index].error = nil
            do {
                let product = try await writer.resolve(product: selected)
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
