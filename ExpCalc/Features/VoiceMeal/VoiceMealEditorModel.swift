import Foundation
import Observation

@MainActor @Observable
final class VoiceMealEditorModel {
    private let extractor: any VoiceFoodExtracting
    let catalog: any VoiceCatalogReading
    private let writer: any VoiceMealWriting
    private let inputCounter = FoodInputCounter()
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
    @ObservationIgnored private var recordingRevision = 0
    @ObservationIgnored var trainingEpoch: UUID?
    @ObservationIgnored var onTrainingExample: ((TrainingExample) -> Void)?
    @ObservationIgnored private var examplesByInput: [UUID: TrainingExample] = [:]
    @ObservationIgnored private var corrections = TrainingCorrections()
    private var microphoneID: UUID?
    private var voiceInputID: UUID?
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
        voiceInputID = nil
        recordingRevision += 1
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
        (extracting || parsing) && rows.count == previous.count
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
        examplesByInput.removeAll()
        corrections = TrainingCorrections()
        microphoneID = nil
        voiceInputID = nil
        recordingRevision += 1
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

    /// Keep a nonempty dictation editable even when extraction returned no food.
    /// This row has no inferred product and can't be written without a manual choice.
    func unmatchedVoiceRow(_ text: String) -> VoiceRow? {
        guard rows.isEmpty, let voiceInputID, !saving, !extracting else { return nil }
        let input = FoodSearchInput(text)
        guard input.term.contains(where: \.isLetter) else { return nil }
        var row = VoiceRow(name: input.term, grams: "", voiceInputID: voiceInputID)
        if let portion = input.portion { row.apply(portion) }
        rows = [row]
        reviewing = true
        return row
    }

    func parseText() async {
        microphoneID = nil
        voiceInputID = nil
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
            recordingRevision += 1
            microphoneID = UUID()
            voiceInputID = UUID()
        }
        if isFinal && text.isEmpty { microphoneID = nil }
        if !text.isEmpty && voiceInputID == nil {
            voiceInputID = UUID()
            microphoneID = UUID()
        }
        hasRecording = !isFinal || !text.isEmpty
        isDictating = !isFinal
        committedText = stableText
        if transcript != text {
            transcript = text
            recordingRevision += 1
        }
        if text.isEmpty { rows = previous }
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
            row.voiceInputID = voiceInputID
            if let grams = editedWeights[row.id] { row.grams = grams }
            return row
        }
        recognitionRevision += 1
    }

    func recognize(_ data: Data?) async throws {
        guard !extracting else { throw CancellationError() }
        extracting = true
        isDictating = false
        defer { extracting = false }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let revision = recordingRevision
        let response: VoiceMeal
        if !text.isEmpty {
            response = try await extractor.extract(.transcript(text, requestID: microphoneID))
        } else if let data {
            if voiceInputID == nil { voiceInputID = UUID() }
            if microphoneID == nil && !data.isEmpty { microphoneID = UUID() }
            response = try await extractor.extract(.audio(data))
        } else {
            throw MealEntryError.emptyRecording
        }
        try Task.checkCancellation()
        guard revision == recordingRevision else { throw CancellationError() }
        let sampleID = microphoneID != nil && !text.isEmpty ? response.sampleId.flatMap(UUID.init(uuidString:)) : nil
        transcript = response.transcript
        applyItems(response.items, sampleID: sampleID)
        guard !rows.isEmpty else { throw MealEntryError.emptyRecording }
        if let microphoneID, let voiceInputID, let onTrainingExample,
           examplesByInput[voiceInputID] == nil, !response.items.isEmpty,
           !response.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var example = TrainingExample(requestId: microphoneID, transcript: response.transcript, items: response.items)
            example.local = response.local == true
            example.consentEpoch = trainingEpoch
            examplesByInput[voiceInputID] = example
            onTrainingExample(example)
        }
        reviewing = true
    }

    @discardableResult
    func loadCandidates(id: UUID, query: String, debounce: Duration = VoicePolicy.reviewSearchDebounce) async -> [Product]? {
        guard query.count >= VoiceProductMatcher.minimumQueryLength, let row = rows.first(where: { $0.id == id }),
              !row.saved, row.product == nil, row.searchedName != query else { return nil }
        do {
            try await Task.sleep(for: debounce)
            let products = try await catalog.candidates(for: query)
            try Task.checkCancellation()
            guard let index = rows.firstIndex(where: { $0.id == id }), rows[index].query == query else { return nil }
            rows[index].searchedName = query
            if rows[index].product == nil {
                rows[index].product = VoiceProductMatcher.bestMatch(products, query: query)
            }
            return products
        } catch {
            guard !Task.isCancelled, let index = rows.firstIndex(where: { $0.id == id && $0.query == query }) else { return nil }
            rows[index].searchedName = query
            return nil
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
        case collected([MealBasket.Item])
        case saved
    }

    func save(day: String, collecting: Bool) async -> SaveResult {
        guard canSave else { return .pending }
        saving = true
        error = nil
        defer { saving = false }
        let meal = chosenMeal ?? initialMeal ?? MealType.inferred(at: .now)
        chosenMeal = meal
        var collected: [MealBasket.Item] = []
        for row in pendingRows {
            guard !Task.isCancelled else { return .pending }
            guard let index = rows.firstIndex(where: { $0.id == row.id }), let weight = row.weight, let selected = row.product else { continue }
            rows[index].error = nil
            do {
                let product = try await writer.resolve(product: selected)
                guard !Task.isCancelled else { return .pending }
                rows[index].product = product
                let example = row.voiceInputID.flatMap { examplesByInput[$0] }
                if collecting {
                    collected.append(MealBasket.Item(product: product, grams: weight, sampleID: row.sampleID,
                                                     voiceInputID: row.voiceInputID, trainingExample: example))
                    continue
                }
                let entryID = try await writer.record(product: product, grams: weight, day: day, meal: meal, sampleID: row.sampleID)
                rows[index].entryID = entryID
                guard !Task.isCancelled else { return .pending }
                corrections.record(example, product: product, grams: weight)
                inputCounter.record(voiceInputID: row.voiceInputID)
            } catch {
                guard !Task.isCancelled, !ConnectionRegion.needsCheck(error) else { return .pending }
                rows[index].error = ConnectionRegion.inlineMessage(for: error)
            }
        }
        if collecting {
            if collected.count == rows.count && !collected.isEmpty { return .collected(collected) }
            error = L("Проверь продукты с ошибками и повтори.")
            return .pending
        }
        if pendingRows.isEmpty {
            corrections.flush(to: onTrainingExample)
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
        error = L("Сохранено %lld из %lld. Проверь ошибки и повтори.", rows.count - pendingRows.count, rows.count)
        return .pending
    }
}
