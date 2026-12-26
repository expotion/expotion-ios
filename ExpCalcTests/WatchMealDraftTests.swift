import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct WatchMealDraftTests {
    actor Fixture: VoiceFoodExtracting, VoiceCatalogReading, VoiceMealWriting {
        let items: [VoiceMealItem]
        let sample = UUID()
        let status: Int?
        let products: [String: [Product]]
        let details: [String: Product]
        var failOnce: String?
        var requests: [String] = []
        var queries: [String] = []
        var detailRequests: [String] = []
        var records: [String] = []
        var confirmations: [[String]] = []
        var saving: Bool { pendingWrite != nil }
        private var pause = false
        private var pendingWrite: CheckedContinuation<Void, Never>?

        func pauseNextWrite() { pause = true }
        func resumeWrite() {
            pause = false
            pendingWrite?.resume()
            pendingWrite = nil
        }

        init(_ items: [VoiceMealItem], failOnce: String? = nil, status: Int? = nil,
             products: [String: [Product]] = [:], details: [String: Product] = [:]) {
            self.items = items
            self.failOnce = failOnce
            self.status = status
            self.products = products
            self.details = details
        }

        func extract(_ input: VoiceFoodInput) async throws -> VoiceMeal {
            guard case let .transcript(text, requestID) = input, requestID != nil else {
                Issue.record("Expected an identified microphone transcript")
                throw APIError.invalidRequest
            }
            requests.append(text)
            if let status { throw APIError.failed(status: status, message: "") }
            return VoiceMeal(transcript: text, items: items, sampleId: sample.uuidString)
        }

        func candidates(for query: String) async throws -> [Product] {
            queries.append(query)
            if let result = products[query] { return result }
            guard query != "неизвестно" else { return [] }
            return [Product(id: query, name: query, caloriesPer100g: 130, externalSource: "yazio")]
        }

        func servingDetails(id: String) async throws -> Product {
            detailRequests.append(id)
            return details[id] ?? Product(id: id, name: id, serving: ProductServing(key: "portion", quantity: 1, grams: 150))
        }

        func resolve(product: Product) async throws -> Product { product }

        func record(product: Product, grams: Double, day: String, meal: MealType, sampleID: UUID?) async throws -> String {
            // A manually recovered empty extraction must not confirm an empty model sample.
            #expect(sampleID == (items.isEmpty ? nil : sample))
            if pause {
                pause = false
                await withCheckedContinuation { pendingWrite = $0 }
            }
            if product.id == failOnce {
                failOnce = nil
                throw MealEntryError.missingProduct
            }
            records.append("\(day) \(meal.rawValue) \(product.id) \(grams)")
            return "entry-" + product.id
        }

        func confirm(sampleID: UUID, entryIDs: [String]) async {
            #expect(sample == sampleID)
            confirmations.append(entryIDs)
        }
    }

    private func food(_ name: String, _ grams: Double? = nil) -> VoiceMealItem {
        VoiceMealItem(name: name, grams: grams, cookingMethod: nil, quantity: nil, unit: nil)
    }

    private func makeDraft(_ fixture: Fixture, onExample: ((TrainingExample) -> Void)? = nil) -> WatchMealDraft {
        let model = VoiceMealEditorModel(extractor: fixture, catalog: fixture, writer: fixture, initialMeal: .breakfast)
        model.onTrainingExample = onExample
        return WatchMealDraft(model: model, day: "2026-12-26")
    }

    @Test func oneTranscriptResolvesServingsAndWaitsForExplicitSave() async throws {
        let fixture = Fixture([
            VoiceMealItem(name: "плов", grams: nil, cookingMethod: nil, quantity: 2, unit: "portion"),
            food("неизвестно", 110)
        ])
        var examples: [TrainingExample] = []
        let draft = makeDraft(fixture) { examples.append($0) }
        let rows = try await draft.parse("  плов и неизвестно  ")
        try #require(rows.count == 2)
        #expect(rows.map(\.grams) == [300, 110])
        #expect(rows.map(\.kcalPer100) == [130, nil])
        #expect(try await draft.parse("плов и неизвестно") == rows)
        #expect(await fixture.requests == ["плов и неизвестно"])
        #expect(await fixture.records.isEmpty)
        #expect(examples.count == 1)

        let portion = WatchPortion(id: rows[0].id, grams: 220.5)
        let saved = try await draft.save(meal: .snack, portions: [portion])
        #expect(saved.map(\.saved) == [true])
        #expect(try await draft.save(meal: .snack, portions: [portion]) == saved)
        #expect(await fixture.records == ["2026-12-26 snack плов 220.5"])
        #expect(await fixture.confirmations == [["entry-плов"]])
        #expect(examples.count == 2)
        #expect(examples.last?.confirmed.map(\.grams) == [220.5])
    }

    @Test func invalidEditNeverSilentlyDropsOrWritesAnyRow() async throws {
        let fixture = Fixture([food("рис"), food("неизвестно")])
        let draft = makeDraft(fixture)
        let rows = try await draft.parse("рис и неизвестно")
        try #require(rows.count == 2)
        let one = WatchPortion(id: rows[0].id, grams: 120)
        for grams in [0, -1, 0.001, Double.nan, Double.infinity, VoicePolicy.maximumAmount + 1] {
            await #expect(throws: WatchIssue.save) {
                try await draft.save(meal: .lunch, portions: [.init(id: one.id, grams: grams)])
            }
        }
        for invalid in [[], [one, one], [one, .init(id: UUID(), grams: 100)], [one, .init(id: rows[1].id, grams: 100)]] {
            await #expect(throws: WatchIssue.save) {
                try await draft.save(meal: .lunch, portions: invalid)
            }
        }
        #expect(try await draft.parse("рис и неизвестно") == rows)
        #expect(await fixture.records.isEmpty)
        #expect(try await draft.save(meal: .lunch, portions: [one]).first?.grams == 120)
    }

    @Test func pickerReusesRankedOptionsAndRecomputesSpokenUnitsWithoutEditingTheRow() async throws {
        let first = Product(id: "first", name: "плов", caloriesPer100g: 130, externalSource: "yazio")
        let other = Product(id: "other", name: "Плов с курицей", brand: "Кафе",
                            caloriesPer100g: 160, externalSource: "yazio")
        let serving = ProductServing(key: "portion", quantity: 2, grams: 220)
        let detailed = Product(id: "other", name: "ignored", serving: serving, servings: [
            serving, .init(key: "gram", quantity: 1, grams: 1),
            .init(key: "custom:Пиала", quantity: 2, grams: 340),
            .init(key: "cup", quantity: 0, grams: 200)
        ])
        let fixture = Fixture([VoiceMealItem(name: "плов", grams: nil, cookingMethod: nil, quantity: 2, unit: "portion")],
                              products: ["плов": [first, other]], details: ["other": detailed])
        let draft = makeDraft(fixture)
        let rows = try await draft.parse("две порции плова")
        let row = try #require(rows.first)
        #expect(row.query == "плов")
        #expect(row.choiceID == nil)
        #expect(row.grams == 300)
        let results = try await draft.search(rowID: row.id, query: " Плов ")
        try #require(results.count == 2)
        #expect(results.map(\.name) == ["плов", "Плов с курицей"])
        #expect(results[1].brand == "Кафе")
        #expect(results[1].servings.isEmpty)
        #expect(await fixture.queries == ["плов"])
        let original = try await draft.details(rowID: row.id, choiceID: nil)
        #expect(original.id == results[0].id)
        #expect(original.grams == 300)
        let replacement = try await draft.details(rowID: row.id, choiceID: results[1].id)
        #expect(replacement.grams == 220)
        #expect(replacement.servings.map(\.grams) == [110, 170])
        #expect(replacement.servings.last?.name == "Пиала")
        #expect(try await draft.details(rowID: row.id, choiceID: replacement.id) == replacement)
        #expect(await fixture.detailRequests == ["first", "other"])
        #expect(try await draft.parse("две порции плова") == rows)
        #expect(await fixture.records.isEmpty)

        let edit = WatchPortion(id: row.id, grams: 340, choiceID: replacement.id)
        let saved = try await draft.save(meal: .lunch, portions: [edit])
        #expect(saved.first?.choiceID == replacement.id)
        #expect(saved.first?.kcalPer100 == 160)
        #expect(saved.first?.name == "Плов с курицей")
        #expect(await fixture.records == ["2026-12-26 lunch other 340.0"])
    }

    @Test func correctedSearchCanResolveAnUnknownRowAndPreservesExplicitGrams() async throws {
        let fixture = Fixture([food("неизвестно", 180)])
        let draft = makeDraft(fixture)
        let rows = try await draft.parse("неизвестно")
        let id = try #require(rows.first?.id)
        #expect(try await draft.search(rowID: id, query: "неизвестно").isEmpty)
        #expect(try await draft.search(rowID: id, query: "я").isEmpty)
        await #expect(throws: WatchIssue.save) {
            try await draft.search(rowID: id, query: String(repeating: "а", count: WatchWire.maximumQueryLength + 1))
        }
        await #expect(throws: WatchIssue.save) { try await draft.details(rowID: id, choiceID: nil) }
        let results = try await draft.search(rowID: id, query: " рис ")
        let option = try #require(results.first)
        #expect(await fixture.queries == ["неизвестно", "рис"])
        #expect(option.grams == 180)
        #expect(try await draft.details(rowID: id, choiceID: option.id).grams == 180)
        #expect(try await draft.parse("неизвестно") == rows)
        let portion = WatchPortion(id: id, grams: 180, choiceID: option.id)
        #expect(try await draft.save(meal: .dinner, portions: [portion]).first?.saved == true)
        #expect(await fixture.records == ["2026-12-26 dinner рис 180.0"])
    }

    @Test func choicesAreRowScopedAndAnInvalidSecondChoiceCannotPartiallyWrite() async throws {
        let fixture = Fixture([food("рис", 80), food("рис", 50)])
        let draft = makeDraft(fixture)
        let rows = try await draft.parse("рис и рис")
        try #require(rows.count == 2)
        let first = try await draft.details(rowID: rows[0].id, choiceID: nil)
        let second = try await draft.details(rowID: rows[1].id, choiceID: nil)
        #expect(first.id != second.id)
        let valid = WatchPortion(id: rows[0].id, grams: 140, choiceID: first.id)
        for invalidID in [first.id, UUID()] {
            await #expect(throws: WatchIssue.save) { try await draft.details(rowID: rows[1].id, choiceID: invalidID) }
            await #expect(throws: WatchIssue.save) {
                try await draft.save(meal: .snack, portions: [valid, .init(id: rows[1].id, grams: 50, choiceID: invalidID)])
            }
        }
        #expect(await fixture.records.isEmpty)
        #expect(try await draft.parse("рис и рис") == rows)
        #expect(try await draft.save(meal: .snack, portions: [valid]).first?.saved == true)
        #expect(await fixture.records == ["2026-12-26 snack рис 140.0"])
    }

    @Test func partialSaveKeepsExplicitChoiceAndOnlyReplacesTheFailedRow() async throws {
        let fixture = Fixture([food("рис", 80), food("сыр", 50)], failOnce: "кефир")
        let draft = makeDraft(fixture)
        let rows = try await draft.parse("рис и сыр")
        try #require(rows.count == 2)
        let first = try await draft.search(rowID: rows[0].id, query: "хлеб")
        let second = try await draft.search(rowID: rows[1].id, query: "кефир")
        let one = WatchPortion(id: rows[0].id, grams: 80, choiceID: try #require(first.first?.id))
        let two = WatchPortion(id: rows[1].id, grams: 50, choiceID: try #require(second.first?.id))
        let partial = try await draft.save(meal: .lunch, portions: [one, two])
        #expect(partial.map(\.saved) == [true, false])
        #expect(partial.map(\.choiceID) == [one.choiceID, two.choiceID])
        await #expect(throws: WatchIssue.save) {
            try await draft.save(meal: .lunch, portions: [.init(id: one.id, grams: 80), two])
        }
        let original = try await draft.details(rowID: two.id, choiceID: nil)
        #expect(original.name == "сыр")
        let corrected = WatchPortion(id: two.id, grams: 70, choiceID: original.id)
        let saved = try await draft.save(meal: .lunch, portions: [one, corrected])
        #expect(saved.map(\.saved) == [true, true])
        #expect(try await draft.save(meal: .lunch, portions: [one, corrected]) == saved)
        #expect(await fixture.records == ["2026-12-26 lunch хлеб 80.0", "2026-12-26 lunch сыр 70.0"])
        #expect(await fixture.confirmations == [["entry-хлеб", "entry-сыр"]])
    }

    @Test func pickerBoundsTheWireAndEvictsOnlyOldUnopenedSearchResults() async throws {
        let label = String(repeating: "текст", count: 40)
        let sizes = (1...16).map { ProductServing(key: "custom:\($0) \(label)", quantity: 1, grams: Double($0)) }
        let products = (1...9).map { index in
            Product(id: "phone-only-\(index)", name: label, brand: label, caloriesPer100g: 100, servings: sizes)
        }
        let invalid = Product(id: "missing", name: "без калорийности")
        let fixture = Fixture([food("рис", 50)], products: ["замена": [invalid] + products])
        let draft = makeDraft(fixture)
        let rows = try await draft.parse("рис")
        let id = try #require(rows.first?.id)
        let options = try await draft.search(rowID: id, query: "замена")
        try #require(options.count == VoiceProductMatcher.candidateLimit)
        #expect(options[0].name.count == ProductLimits.maxNameLength)
        #expect(options[0].brand?.count == ProductLimits.maxBrandLength)
        let details = try await draft.details(rowID: id, choiceID: options[0].id)
        #expect(details.servings.count == 12)
        #expect(details.servings.allSatisfy { $0.name.count <= 32 })
        let packet = try WatchWire.encode(WatchReply.details(details))
        #expect(packet.range(of: Data("phone-only-1".utf8)) == nil)
        for index in 1...30 {
            _ = try await draft.search(rowID: id, query: "новый \(index)")
        }
        await #expect(throws: WatchIssue.save) { try await draft.details(rowID: id, choiceID: options[1].id) }
        #expect(try await draft.details(rowID: id, choiceID: options[0].id) == details)
        #expect(try await draft.details(rowID: id, choiceID: nil).name == "рис")
        #expect(await fixture.records.isEmpty)
    }

    @Test func partialRetryLocksSuccessfulRowsAndTheChosenMeal() async throws {
        let fixture = Fixture([food("плов", 110), food("рис", 150)], failOnce: "рис")
        let draft = makeDraft(fixture)
        let rows = try await draft.parse("плов и рис")
        try #require(rows.count == 2)
        let portions = rows.map { WatchPortion(id: $0.id, grams: 100) }
        let partial = try await draft.save(meal: .dinner, portions: portions)
        #expect(partial.map(\.saved) == [true, false])
        #expect(await fixture.confirmations.isEmpty)
        await #expect(throws: WatchIssue.save) { try await draft.save(meal: .lunch, portions: portions) }
        await #expect(throws: WatchIssue.save) { try await draft.save(meal: .dinner, portions: [portions[1]]) }
        await #expect(throws: WatchIssue.save) {
            try await draft.save(meal: .dinner, portions: [.init(id: rows[0].id, grams: 80), portions[1]])
        }
        let corrected = [portions[0], WatchPortion(id: rows[1].id, grams: 95)]
        let finished = try await draft.save(meal: .dinner, portions: corrected)
        #expect(finished.map(\.saved) == [true, true])
        #expect(await fixture.records == ["2026-12-26 dinner плов 100.0", "2026-12-26 dinner рис 95.0"])
        #expect(await fixture.confirmations == [["entry-плов", "entry-рис"]])
    }

    @Test func concurrentSaveCannotDropOrRewriteAnInFlightEntry() async throws {
        let fixture = Fixture([food("плов", 150)])
        let draft = makeDraft(fixture)
        let rows = try await draft.parse("плов")
        let id = try #require(rows.first?.id)
        await fixture.pauseNextWrite()
        let first = Task { try await draft.save(meal: .lunch, portions: [.init(id: id, grams: 150)]) }
        for _ in 0..<1000 {
            if await fixture.saving { break }
            await Task.yield()
        }
        guard await fixture.saving else {
            await fixture.resumeWrite()
            _ = try await first.value
            Issue.record("The first save did not reach the writer")
            return
        }
        await #expect(throws: WatchIssue.busy) {
            try await draft.save(meal: .dinner, portions: [.init(id: id, grams: 400)])
        }
        await fixture.resumeWrite()
        #expect(try await first.value.first?.saved == true)
        #expect(await fixture.records == ["2026-12-26 lunch плов 150.0"])
    }

    @Test func cancellationDuringAWriteStopsTheFollowingEntries() async throws {
        let fixture = Fixture([food("плов", 150), food("рис", 100)])
        let draft = makeDraft(fixture)
        let rows = try await draft.parse("плов и рис")
        let portions = rows.map { WatchPortion(id: $0.id, grams: $0.grams ?? 100) }
        await fixture.pauseNextWrite()
        let write = Task { try await draft.save(meal: .lunch, portions: portions) }
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !(await fixture.saving), ContinuousClock.now < deadline { await Task.yield() }
        let started = await fixture.saving
        write.cancel()
        await fixture.resumeWrite()
        _ = await write.result
        #expect(started)
        #expect(await fixture.records == ["2026-12-26 lunch плов 150.0"])
        #expect(await fixture.confirmations.isEmpty)
    }

    @Test func missingExtractionCanBeRecoveredWithoutAutomaticCatalogOrDiaryWrites() async throws {
        let fixture = Fixture([])
        var examples: [TrainingExample] = []
        let draft = makeDraft(fixture) { examples.append($0) }
        let rows = try await draft.parse("Ржаной тост 75 г.")
        let row = try #require(rows.first)
        #expect(row.query == "Ржаной тост")
        #expect(row.grams == 75)
        #expect(row.kcalPer100 == nil)
        #expect(await fixture.queries.isEmpty)
        await #expect(throws: WatchIssue.save) {
            try await draft.save(meal: .breakfast, portions: [.init(id: row.id, grams: 75)])
        }
        #expect(await fixture.records.isEmpty)
        let choices = try await draft.search(rowID: row.id, query: "тост")
        let choice = try #require(choices.first)
        #expect(choice.grams == 75)
        _ = try await draft.save(meal: .breakfast, portions: [.init(id: row.id, grams: 75, choiceID: choice.id)])
        #expect(await fixture.records == ["2026-12-26 breakfast тост 75.0"])
        #expect(await fixture.requests.count == 1)
        #expect(await fixture.confirmations.isEmpty)
        #expect(examples.isEmpty)
    }

    @Test func emptyOversizedAndDeniedRequestsCannotBecomeDiaryWrites() async throws {
        let fixture = Fixture([])
        let draft = makeDraft(fixture)
        await #expect(throws: WatchIssue.empty) { try await draft.parse(" \n ") }
        #expect(await fixture.requests.isEmpty)
        await #expect(throws: WatchIssue.empty) { try await draft.parse("...") }
        let oversize = makeDraft(Fixture(Array(repeating: food("рис", 100), count: 21)))
        await #expect(throws: WatchIssue.tooMany) { try await oversize.parse("рис") }
        await #expect(throws: WatchIssue.expired) { try await oversize.save(meal: .breakfast, portions: []) }
        for (status, issue) in [(403, WatchIssue.disabled), (429, .limit), (401, .phone), (503, .connection)] {
            let failed = makeDraft(Fixture([], status: status))
            await #expect(throws: issue) { try await failed.parse("рис") }
        }
    }
}
