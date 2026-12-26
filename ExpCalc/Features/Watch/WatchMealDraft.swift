import Foundation

/// One watch dictation owns one phone editor. Product IDs and training metadata stay on the phone.
@MainActor
final class WatchMealDraft {
    private let model: VoiceMealEditorModel
    private let day: String
    private var parsing = false
    private var parsedText: String?

    init(model: VoiceMealEditorModel, day: String) {
        self.model = model
        self.day = day
    }

    func parse(_ transcript: String) async throws -> [WatchFood] {
        try Task.checkCancellation()
        guard !parsing, !model.saving else { throw WatchIssue.busy }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw WatchIssue.empty }
        if let parsedText {
            guard text == parsedText else { throw WatchIssue.expired }
            return foods
        }
        guard model.rows.isEmpty else { throw WatchIssue.expired }
        parsing = true
        defer { parsing = false }

        // A final microphone transcript keeps the iPhone's quota, analytics and consent handling.
        model.updateTranscript(text, text, true)
        do {
            try await model.recognize(nil)
        } catch is CancellationError {
            throw CancellationError()
        } catch MealEntryError.emptyRecording {
            throw WatchIssue.empty
        } catch APIError.failed(status: 429, message: _) {
            throw WatchIssue.limit
        } catch APIError.failed(status: 403, message: _) {
            throw WatchIssue.disabled
        } catch APIError.failed(status: 401, message: _) {
            throw WatchIssue.phone
        } catch {
            throw WatchIssue.connection
        }
        guard model.rows.count <= 20 else { throw WatchIssue.tooMany }

        // There is no interactive search on the watch. Resolve exact matches and serving sizes
        // before presenting the review, keeping the number of simultaneous catalog reads bounded.
        await withTaskGroup(of: Void.self) { group in
            for (index, row) in model.rows.enumerated() {
                if index >= 4 { await group.next() }
                guard !Task.isCancelled else { return }
                let id = row.id, query = row.query
                group.addTask { [model] in
                    await model.loadCandidates(id: id, query: query, debounce: .zero)
                    if !Task.isCancelled { await model.loadServingDetails(id: id) }
                }
            }
        }
        try Task.checkCancellation()
        parsedText = text
        return foods
    }

    func save(meal: WatchMeal, portions: [WatchPortion]) async throws -> [WatchFood] {
        try Task.checkCancellation()
        guard !parsing, !model.saving else { throw WatchIssue.busy }
        guard parsedText != nil else { throw WatchIssue.expired }
        guard let choice = MealType(rawValue: meal.rawValue), !portions.isEmpty,
              portions.count <= model.rows.count else { throw WatchIssue.save }

        // Validate the entire edit before dropping omitted rows or changing any weights.
        // A partial retry must preserve all successful entries and their original meal.
        var weights: [UUID: Double] = [:]
        for portion in portions {
            guard weights[portion.id] == nil,
                  let row = model.rows.first(where: { $0.id == portion.id }),
                  portion.grams.isFinite, (0.01...VoicePolicy.maximumAmount).contains(portion.grams),
                  row.saved || calories(row) != nil else { throw WatchIssue.save }
            weights[portion.id] = portion.grams
        }
        for row in model.rows where row.saved {
            guard choice == model.chosenMeal, let grams = weights[row.id],
                  row.weight == grams else { throw WatchIssue.save }
        }
        for row in model.rows where !row.saved {
            if let grams = weights[row.id], let product = row.product {
                model.setPortion(product, grams: grams, id: row.id, meal: choice)
            } else {
                model.remove(row)
            }
        }
        if model.canSave {
            _ = await model.save(day: day, collecting: false)
        }
        return foods
    }

    private func calories(_ row: VoiceRow) -> Double? {
        guard let product = row.product, !product.hasInvalidDiaryNutrition else { return nil }
        return ProductLimits.calories(product.caloriesPer100g)
    }

    private var foods: [WatchFood] {
        model.rows.map { row in
            WatchFood(id: row.id, name: ProductLimits.name(row.product?.name ?? row.query),
                      grams: row.weight, kcalPer100: calories(row), saved: row.saved)
        }
    }
}
