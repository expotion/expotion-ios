import Foundation

/// One watch dictation owns one phone editor. Product IDs and training metadata stay on the phone.
@MainActor
final class WatchMealDraft {
    private final class Option {
        let id = UUID()
        var product: Product
        var detailed = false

        init(_ product: Product) { self.product = product }
    }

    // A choice belongs to one row, even when two rows mention the same catalog product.
    // Keep the original result, recently viewed choices and any partial save across new searches.
    private final class Menu {
        var initial: [Option]?
        var original: Option?
        var applied: Option?
        var selected: Option?
        private var viewed: [Option] = []
        private var recent: [Option] = []

        private var known: [Option] {
            var result = (initial ?? []) + recent + viewed
            if let applied { result.append(applied) }
            if let selected { result.append(selected) }
            return result
        }

        func opened(_ option: Option) {
            // Until save, only the watch knows whether a portion sheet was committed or cancelled.
            viewed.removeAll { $0.id == option.id }
            viewed.append(option)
            if viewed.count > 12 { viewed.removeFirst() }
        }

        func option(_ id: UUID?) -> Option? {
            guard let id else { return original }
            return known.first { $0.id == id }
        }

        func remember(_ products: [Product]) -> [Option] {
            var seen = Set<String>()
            var results = [Option]()
            let existing = known
            for product in products where seen.insert(product.id).inserted {
                guard !product.id.isEmpty, !ProductLimits.name(product.name).isEmpty,
                      !product.hasInvalidDiaryNutrition, ProductLimits.calories(product.caloriesPer100g) != nil else { continue }
                results.append(existing.first { $0.product.id == product.id } ?? Option(product))
                if results.count == VoiceProductMatcher.candidateLimit { break }
            }
            recent.removeAll { seen.contains($0.product.id) }
            recent = Array((recent + results).suffix(4 * VoiceProductMatcher.candidateLimit))
            return results
        }
    }

    private let model: VoiceMealEditorModel
    private let day: String
    private var parsing = false
    private var parsedText: String?
    private var menus: [UUID: Menu] = [:]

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
            // A transcript with no extracted items can still be corrected. Don't
            // send it to the catalog unless the user opens the product picker.
            try Task.checkCancellation()
            guard let row = model.unmatchedVoiceRow(text) else { throw WatchIssue.empty }
            menus[row.id] = Menu()
            parsedText = text
            return foods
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

        // Reuse the editor's ranked results when the watch opens a picker.
        await withTaskGroup(of: Void.self) { group in
            for (index, row) in model.rows.enumerated() {
                if index >= 4 { await group.next() }
                guard !Task.isCancelled else { return }
                let id = row.id, query = row.query
                group.addTask { await self.prepare(rowID: id, query: query) }
            }
        }
        try Task.checkCancellation()
        parsedText = text
        return foods
    }

    private func prepare(rowID: UUID, query: String) async {
        let menu = Menu()
        menus[rowID] = menu
        guard let products = await model.loadCandidates(id: rowID, query: query, debounce: .zero),
              !Task.isCancelled else { return }
        menu.initial = menu.remember(products)
        await model.loadServingDetails(id: rowID)
        guard let product = model.rows.first(where: { $0.id == rowID })?.product,
              let original = menu.initial?.first(where: { $0.product.id == product.id }) else { return }
        original.detailed = product != original.product
        original.product = product
        menu.original = original
    }

    private func editable(_ id: UUID) throws -> (VoiceRow, Menu) {
        try Task.checkCancellation()
        guard !parsing, !model.saving else { throw WatchIssue.busy }
        guard parsedText != nil else { throw WatchIssue.expired }
        guard let row = model.rows.first(where: { $0.id == id && !$0.saved }),
              let menu = menus[id] else { throw WatchIssue.save }
        return (row, menu)
    }

    func search(rowID: UUID, query: String, keeping current: UUID? = nil) async throws -> [WatchChoice] {
        let (row, menu) = try editable(rowID)
        let phrase = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard phrase.count >= WatchWire.minimumQueryLength else { return [] }
        guard phrase.count <= WatchWire.maximumQueryLength else { throw WatchIssue.save }
        // Browsing another product can evict previews. Cancelling must still leave
        // the previously chosen food available for a later diary write.
        if let current {
            guard let selected = menu.option(current) else { throw WatchIssue.save }
            menu.selected = selected
        }
        let results: [Option]
        if phrase.caseInsensitiveCompare(row.query) == .orderedSame, let initial = menu.initial {
            results = initial
        } else {
            let products: [Product]
            do {
                products = try await model.catalog.candidates(for: phrase)
            } catch {
                try Task.checkCancellation()
                throw WatchIssue.connection
            }
            _ = try editable(rowID)
            results = menu.remember(products)
        }
        return try results.map { try choice($0, row: row, includeServings: false) }
    }

    func details(rowID: UUID, choiceID: UUID?) async throws -> WatchChoice {
        let (row, menu) = try editable(rowID)
        guard let option = menu.option(choiceID) else { throw WatchIssue.save }
        if !option.detailed, option.product.externalSource == "yazio" {
            let details = try? await model.catalog.servingDetails(id: option.product.id)
            _ = try editable(rowID)
            // A missing serving catalog should still allow entry in grams.
            if !option.detailed, let details, details.id == option.product.id {
                var units = option.product.servings ?? []
                if let original = option.product.serving, original.key != details.serving?.key {
                    units.append(original)
                }
                option.product.serving = details.serving ?? option.product.serving
                option.product.servings = units + (details.servings ?? [])
                option.detailed = true
            }
        }
        menu.opened(option)
        return try choice(option, row: row, includeServings: true)
    }

    private func choice(_ option: Option, row: VoiceRow, includeServings: Bool) throws -> WatchChoice {
        let product = option.product
        var preview = row
        preview.product = product
        guard let kcal = calories(preview) else { throw WatchIssue.save }
        return WatchChoice(id: option.id, name: wireName(product.name),
                           brand: ProductLimits.brand(product.brand).map { wireText($0, limit: ProductLimits.maxBrandLength) },
                           kcalPer100: kcal,
                           grams: preview.weight, servings: includeServings ? servings(product) : [])
    }

    // A single composed character may contain many code units in a binary plist.
    private func wireText(_ text: String, limit: Int) -> String {
        var remaining = limit * 2
        return String(text.prefix(limit).prefix { character in
            remaining -= String(character).utf16.count
            return remaining >= 0
        })
    }

    private func wireName(_ text: String) -> String {
        wireText(ProductLimits.name(text), limit: ProductLimits.maxNameLength)
    }

    private func servings(_ product: Product) -> [WatchServing] {
        var result: [WatchServing] = []
        for serving in PortionSelection(grams: "").options(for: product) {
            guard let grams = serving.gramsPerUnit, (0.01...VoicePolicy.maximumAmount).contains(grams) else { continue }
            let label = ["ml", "milliliter", "millilitre"].contains(serving.key)
                ? VoiceMealUnit.ml.label : serving.customName ?? serving.name.capitalized
            guard let name = nonemptyFoodText(wireText(label, limit: 32)),
                  !result.contains(where: { $0.name == name && $0.grams == grams }) else { continue }
            result.append(WatchServing(name: name, grams: grams))
            if result.count == 12 { break }
        }
        return result
    }

    func save(meal: WatchMeal, portions: [WatchPortion]) async throws -> [WatchFood] {
        try Task.checkCancellation()
        guard !parsing, !model.saving else { throw WatchIssue.busy }
        guard parsedText != nil else { throw WatchIssue.expired }
        guard let choice = MealType(rawValue: meal.rawValue), !portions.isEmpty,
              portions.count <= model.rows.count else { throw WatchIssue.save }

        // Validate the entire edit before dropping omitted rows or changing any weights.
        // A partial retry must preserve all successful entries and their original meal.
        var edits: [UUID: (WatchPortion, Option)] = [:]
        for portion in portions {
            guard edits[portion.id] == nil,
                  let row = model.rows.first(where: { $0.id == portion.id }),
                  portion.grams.isFinite, (0.01...VoicePolicy.maximumAmount).contains(portion.grams),
                  let option = menus[row.id]?.option(portion.choiceID) else { throw WatchIssue.save }
            edits[row.id] = (portion, option)
        }
        for row in model.rows where row.saved {
            guard choice == model.chosenMeal, let (portion, _) = edits[row.id],
                  menus[row.id]?.applied?.id == portion.choiceID,
                  row.grams == VoiceRow.formatAmount(portion.grams) else { throw WatchIssue.save }
        }
        for row in model.rows where !row.saved {
            if let (portion, option) = edits[row.id] {
                menus[row.id]?.applied = portion.choiceID == nil ? nil : option
                model.setPortion(option.product, grams: portion.grams, id: row.id, meal: choice)
            } else {
                menus.removeValue(forKey: row.id)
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
            WatchFood(id: row.id, name: wireName(row.product?.name ?? row.query),
                      grams: row.weight, kcalPer100: calories(row), saved: row.saved,
                      choiceID: menus[row.id]?.applied?.id, query: wireText(row.query, limit: WatchWire.maximumQueryLength))
        }
    }
}
