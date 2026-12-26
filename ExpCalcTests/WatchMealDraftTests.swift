import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct WatchMealDraftTests {
    actor Fixture: VoiceFoodExtracting, VoiceCatalogReading, VoiceMealWriting {
        let items: [VoiceMealItem]
        let sample = UUID()
        let status: Int?
        var failOnce: String?
        var requests: [String] = []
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

        init(_ items: [VoiceMealItem], failOnce: String? = nil, status: Int? = nil) {
            self.items = items
            self.failOnce = failOnce
            self.status = status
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
            guard query != "неизвестно" else { return [] }
            return [Product(id: query, name: query, caloriesPer100g: 130, externalSource: "yazio")]
        }

        func servingDetails(id: String) async throws -> Product {
            Product(id: id, name: id, serving: ProductServing(key: "portion", quantity: 1, grams: 150))
        }

        func resolve(product: Product) async throws -> Product { product }

        func record(product: Product, grams: Double, day: String, meal: MealType, sampleID: UUID?) async throws -> String {
            #expect(sampleID == sample)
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

    @Test func emptyOversizedAndDeniedRequestsCannotBecomeDiaryWrites() async throws {
        let fixture = Fixture([])
        let draft = makeDraft(fixture)
        await #expect(throws: WatchIssue.empty) { try await draft.parse(" \n ") }
        #expect(await fixture.requests.isEmpty)
        await #expect(throws: WatchIssue.empty) { try await draft.parse("ничего") }
        let oversize = makeDraft(Fixture(Array(repeating: food("рис", 100), count: 21)))
        await #expect(throws: WatchIssue.tooMany) { try await oversize.parse("рис") }
        await #expect(throws: WatchIssue.expired) { try await oversize.save(meal: .breakfast, portions: []) }
        for (status, issue) in [(403, WatchIssue.disabled), (429, .limit), (401, .phone), (503, .connection)] {
            let failed = makeDraft(Fixture([], status: status))
            await #expect(throws: issue) { try await failed.parse("рис") }
        }
    }
}
