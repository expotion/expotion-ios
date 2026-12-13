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
    var usingVoice = true

    var chosenMeal: MealType?
    var transcript = ""
    var committedText = ""
    @ObservationIgnored private var preview = VoicePreviewGate()
    private var microphoneID: UUID?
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
        microphoneID = nil
        preview = VoicePreviewGate()
        previous = rows
        removed = [:]
        editedWeights = [:]
        typedText = ""
        transcript = ""
        committedText = ""
        error = nil
        hasRecording = false
        usingVoice = true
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
        microphoneID = nil
        preview = VoicePreviewGate()
        previous = []
        removed = [:]
        editedWeights = [:]
        rows = []
        transcript = ""
        committedText = ""
        error = nil
        usingVoice = true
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
        microphoneID = nil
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
        if !isDictating && !isFinal {
            preview = VoicePreviewGate()
            microphoneID = UUID()
        }
        if isFinal && text.isEmpty { microphoneID = nil }
        if isFinal { preview.level(nil) }
        hasRecording = !isFinal || !text.isEmpty
        isDictating = !isFinal
        committedText = stableText
        if transcript != text {
            transcript = text
            preview.textChanged()
        }
        if text.isEmpty { rows = previous }
    }

    func updateLevel(_ level: Float?, now: ContinuousClock.Instant = .now) {
        preview.level(level, now: now)
    }

    func previewProducts() async {
        while !Task.isCancelled, isDictating {
            do { try await Task.sleep(for: VoicePolicy.transcriptCheckInterval) }
            catch { return }
            await previewIfReady()
        }
    }

    func previewIfReady(now: ContinuousClock.Instant = .now) async {
        guard isDictating, !Task.isCancelled, let draft = preview.take(transcript, now: now) else { return }
        let revision = preview.revision
        do {
            let result = try await extractor.extract(.transcript(draft, partial: true))
            guard !Task.isCancelled, isDictating, revision == preview.revision else { return }
            applyItems(result.items)
        } catch {
            // A failed preview still counts. The final pass is independent.
        }
    }

    private func applyItems(_ items: [VoiceMealItem], sampleID: UUID? = nil) {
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
            row.sampleID = sampleID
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
        let revision = preview.revision
        let response: VoiceMeal
        if !text.isEmpty {
            response = try await extractor.extract(.transcript(text, partial: false, requestID: microphoneID))
        } else if let data {
            response = try await extractor.extract(.audio(data))
        } else {
            throw MealEntryError.emptyRecording
        }
        try Task.checkCancellation()
        guard revision == preview.revision else { throw CancellationError() }
        let sampleID = microphoneID != nil && !text.isEmpty ? response.sampleId.flatMap(UUID.init(uuidString:)) : nil
        transcript = response.transcript
        applyItems(response.items, sampleID: sampleID)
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
        case collected([(Product, Double, UUID?)])
        case saved
    }

    func save(day: String, collecting: Bool) async -> SaveResult {
        guard canSave else { return .pending }
        saving = true
        error = nil
        defer { saving = false }
        let meal = chosenMeal ?? initialMeal ?? MealType.inferred(at: .now)
        chosenMeal = meal
        var collected: [(Product, Double, UUID?)] = []
        for row in pendingRows {
            guard let index = rows.firstIndex(where: { $0.id == row.id }), let weight = row.weight, let selected = row.product else { continue }
            rows[index].error = nil
            do {
                let product = try await writer.resolve(product: selected)
                rows[index].product = product
                if collecting {
                    collected.append((product, weight, row.sampleID))
                    continue
                }
                let entryID = try await writer.record(product: product, grams: weight, day: day, meal: meal, sampleID: row.sampleID)
                rows[index].entryID = entryID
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
        if pendingRows.isEmpty {
            // Each supplement is a separate dictation. Manual additions have no sample.
            var entries: [UUID: [String]] = [:]
            for row in rows {
                if let sample = row.sampleID, let entry = row.entryID {
                    entries[sample, default: []].append(entry)
                }
            }
            for (sample, ids) in entries {
                await writer.confirm(sampleID: sample, entryIDs: ids)
            }
            return .saved
        }
        error = "Сохранено \(rows.count - pendingRows.count) из \(rows.count). Проверь ошибки и повтори."
        return .pending
    }
}
