import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct VoiceMealEditorTests {
    private actor Fixture: VoiceFoodExtracting, VoiceCatalogReading, VoiceMealWriting {
        var requests: [String] = []
        var requestIDs: [UUID?] = []
        let sampleID = UUID()
        var confirmations: [[String]] = []
        func confirm(sampleID: UUID, entryIDs: [String]) async {
            #expect(sampleID == self.sampleID)
            confirmations.append(entryIDs)
        }
        var texts: [String] = []
        var shouldBlock = false
        func blockNext() { shouldBlock = true }
        private var blocked: CheckedContinuation<Void, Never>?
        func release() { blocked?.resume() }
        var isBlocked: Bool { blocked != nil }
        var savedIDs: [String] = []
        var meals: [MealType] = []
        private var failedOnce = false

        func extract(_ input: VoiceFoodInput) async throws -> VoiceMeal {
            switch input {
            case let .transcript(text, requestID):
                requestIDs.append(requestID)
                requests.append("final")
                texts.append(text)
                if shouldBlock { await withCheckedContinuation { blocked = $0 } }
                var result = VoiceMeal.local(text)
                result.sampleId = sampleID.uuidString
                return result
            case .audio:
                requests.append("audio")
                return VoiceMeal.local("рис 100 г")
            }
        }

        func candidates(for query: String) async throws -> [Product] {
            [Product(id: query, name: query, externalSource: "yazio")]
        }

        func servingDetails(id: String) async throws -> Product {
            Product(id: id, name: id, serving: ProductServing(key: "portion", quantity: 1, grams: 150))
        }

        func resolve(product: Product) async throws -> Product {
            product
        }

        func record(product: Product, grams: Double, day: String, meal: MealType, sampleID: UUID?) async throws -> String {
            if product.id == "рис", !failedOnce {
                failedOnce = true
                throw MealEntryError.missingProduct
            }
            savedIDs.append(product.id)
            meals.append(meal)
            return "entry-" + product.id
        }
    }

    private func editor(_ fixture: Fixture) -> VoiceMealEditorModel {
        VoiceMealEditorModel(extractor: fixture, catalog: fixture, writer: fixture, initialMeal: .lunch)
    }

    @Test func transcriptTakesPriorityAndBasketDoesNotWriteDiary() async throws {
        let fixture = Fixture()
        let model = editor(fixture)
        model.updateTranscript("плов 2 порции", "плов", true)
        try await model.recognize(Data([1]))
        #expect(await fixture.requests == ["final"])
        #expect(model.reviewing)
        #expect(!model.canSave)
        let row = try #require(model.rows.first)
        await model.loadCandidates(id: row.id, query: row.query, debounce: .zero)
        await model.loadServingDetails(id: row.id)
        #expect(model.canSave)
        guard case .collected(let items) = await model.save(day: "2026-12-12", collecting: true) else {
            Issue.record("Expected basket items")
            return
        }
        #expect(items.count == 1)
        #expect(items.first?.product.name == "плов")
        #expect(items.first?.grams == 300)
        #expect(items.first?.trainingExample == nil)
        #expect(await fixture.savedIDs.isEmpty)
    }

    @Test func evolvingTranscriptStaysLocalUntilStop() async throws {
        let fixture = Fixture()
        let model = editor(fixture)
        for text in ["говядина 200 г", "говядина жаренная на гриле", "говядина жаренная на гриле стейк"] {
            model.updateTranscript(text, "говядина", false)
            #expect(model.transcript == text)
            #expect(model.committedText == "говядина")
            #expect(model.rows.isEmpty && !model.showSkeleton)
        }
        let text = "говядина жаренная на гриле стейк стриплойн 200 г"
        model.updateTranscript(text, text, true)
        #expect(await fixture.requests.isEmpty)
        try await model.recognize(Data([1]))
        #expect(await fixture.requests == ["final"])
        #expect(await fixture.texts == [text])
        #expect(await fixture.requestIDs.compactMap { $0 }.count == 1)
        #expect(model.recognitionRevision == 1)
    }

    @Test func duplicateStopAndAbandonedRecordingCannotReplaceRows() async throws {
        let fixture = Fixture()
        let model = editor(fixture)
        model.updateTranscript("рис 100 г", "", false)
        model.updateTranscript("рис 100 г", "", true)
        await fixture.blockNext()
        let first = Task { try await model.recognize(nil) }
        for _ in 0..<1000 {
            if await fixture.isBlocked { break }
            await Task.yield()
        }
        try #require(await fixture.isBlocked)
        await #expect(throws: CancellationError.self) { try await model.recognize(nil) }
        model.restart()
        await fixture.release()
        await #expect(throws: CancellationError.self) { try await first.value }
        #expect(model.rows.isEmpty && !model.reviewing)
        #expect(await fixture.requests == ["final"])
    }

    @Test func onlyFinalMicrophoneResultAndCompletedCorrectionsAreCollected() async throws {
        let fixture = Fixture()
        let model = editor(fixture)
        var examples: [TrainingExample] = []
        model.onTrainingExample = { examples.append($0) }
        let text = "плов 150 г и рис 200 г"
        model.updateTranscript("плов", "", false)
        model.updateTranscript(text, text, true)
        #expect(examples.isEmpty)
        try await model.recognize(nil)
        try await model.recognize(nil)
        let request = try #require(await fixture.requestIDs.first ?? nil)
        #expect(examples.map(\.requestId) == [request])
        #expect(examples.first?.transcript == text)
        #expect(examples.first?.local == true)
        #expect(examples.first?.items.map(\.name) == ["плов", "рис"])
        model.supplement()
        model.typedText = "молоко 200 г"
        await model.parseText()
        for row in model.rows {
            await model.loadCandidates(id: row.id, query: row.query, debounce: .zero)
        }
        _ = await model.save(day: "2026-12-12", collecting: false)
        #expect(examples.count == 1)
        let rice = try #require(model.rows.first { $0.query == "рис" })
        model.setPortion(Product(id: "rice", name: "Рис белый"), grams: 80, id: rice.id, meal: .lunch)
        _ = await model.save(day: "2026-12-12", collecting: false)
        _ = await model.save(day: "2026-12-12", collecting: false)
        #expect(examples.map(\.requestId) == [request, request])
        let corrected = try #require(examples.last?.confirmed)
        #expect(corrected.map(\.name) == ["плов", "Рис белый"])
        #expect(corrected.map(\.grams) == [150, 80])
    }

    @Test func onlyCompleteDiaryWriteConfirmsVoiceInOrder() async throws {
        let fixture = Fixture()
        let model = editor(fixture)
        model.updateTranscript("", "", false)
        model.updateTranscript("плов 150 г и рис 200 г", "", true)
        try await model.recognize(nil)
        for row in model.rows {
            await model.loadCandidates(id: row.id, query: row.query, debounce: .zero)
        }
        let first = try #require(await fixture.requestIDs.first ?? nil)
        #expect(await fixture.confirmations.isEmpty)
        _ = await model.save(day: "2026-12-12", collecting: false)
        #expect(await fixture.confirmations.isEmpty)
        _ = await model.save(day: "2026-12-12", collecting: false)
        #expect(await fixture.confirmations == [["entry-плов", "entry-рис"]])
        model.restart()
        model.updateTranscript("", "", false)
        model.updateTranscript("рис 100 г", "", true)
        try await model.recognize(nil)
        let second = try #require(await fixture.requestIDs.last ?? nil)
        #expect(first != second)
    }

    @Test func manualSupplementDoesNotJoinMicrophoneSample() async throws {
        let fixture = Fixture()
        let model = editor(fixture)
        model.updateTranscript("", "", false)
        model.updateTranscript("плов 150 г", "", true)
        try await model.recognize(nil)
        model.supplement()
        model.typedText = "сыр 100 г"
        await model.parseText()
        for row in model.rows {
            await model.loadCandidates(id: row.id, query: row.query, debounce: .zero)
        }
        guard case .collected(let items) = await model.save(day: "2026-12-12", collecting: true) else {
            Issue.record("Expected mixed basket")
            return
        }
        #expect(items.map { $0.sampleID } == [fixture.sampleID, nil])
        #expect(items[0].voiceInputID != nil)
        #expect(items[1].voiceInputID == nil)
        _ = await model.save(day: "2026-12-12", collecting: false)
        #expect(await fixture.confirmations == [["entry-плов"]])
    }

    @Test func mixedBasketKeepsOneIndependentGroupPerDictation() async throws {
        let model = editor(Fixture())
        var examples: [TrainingExample] = []
        model.onTrainingExample = { examples.append($0) }
        for text in ["плов 150 г и рис 200 г", "сыр 100 г"] {
            if !model.rows.isEmpty { model.supplement() }
            model.updateTranscript("", "", false)
            model.updateTranscript(text, text, true)
            try await model.recognize(nil)
        }
        model.supplement()
        model.typedText = "рис 100 г"
        await model.parseText()
        for row in model.rows {
            await model.loadCandidates(id: row.id, query: row.query, debounce: .zero)
        }
        guard case .collected(let items) = await model.save(day: "2026-12-12", collecting: true) else {
            Issue.record("Expected mixed basket")
            return
        }
        let basket = MealBasket()
        for item in items { basket.add(item) }
        try #require(basket.items.count == 4)
        let first = try #require(basket.items[0].voiceInputID)
        let second = try #require(basket.items[2].voiceInputID)
        #expect(first != second)
        // The fixture returns the same training sample for both dictations.
        #expect(basket.items[0].sampleID == basket.items[2].sampleID)
        basket.update(basket.items[1].id, grams: 120)
        #expect(basket.items.map { $0.voiceInputID } == [first, first, second, nil])
        try #require(examples.count == 2)
        let ids = examples.map(\.requestId)
        #expect(items.map { $0.trainingExample?.requestId } == [ids[0], ids[0], ids[1], nil])
        var confirmed: [TrainingExample] = []
        basket.onTrainingExample = { confirmed.append($0) }
        do {
            try await basket.saveEntries { item in
                if item.grams == 120 { throw APIError.noReadyRoute }
                return item.id.uuidString
            } confirm: { _, _ in Issue.record("Partial confirmation") }
        } catch APIError.noReadyRoute {}
        #expect(confirmed.isEmpty)
        try await basket.saveEntries { $0.id.uuidString } confirm: { _, _ in }
        try await basket.saveEntries { $0.id.uuidString } confirm: { _, _ in }
        #expect(confirmed.count == 2)
        let one = try #require(confirmed.first { $0.requestId == ids[0] }?.confirmed)
        let two = try #require(confirmed.first { $0.requestId == ids[1] }?.confirmed)
        #expect(one.map(\.grams) == [150, 120])
        #expect(two.map(\.name) == ["сыр"])
    }

    @Test func audioFallbackAndRestart() async throws {
        let fixture = Fixture()
        let model = editor(fixture)
        var examples: [TrainingExample] = []
        model.onTrainingExample = { examples.append($0) }
        try await model.recognize(Data([1]))
        #expect(examples.map(\.transcript) == ["рис 100 г"])
        #expect(await fixture.requests == ["audio"])
        #expect(model.rows.first?.weight == 100)
        #expect(model.rows.first?.voiceInputID != nil)
        #expect(model.rows.first?.sampleID == nil)
        model.restart()
        #expect(!model.reviewing)
        #expect(model.rows.isEmpty)
        #expect(model.transcript.isEmpty)
    }

    @Test func supplementKeepsEditedPortionAndRemovedRowsStayRemoved() async throws {
        let model = editor(Fixture())
        model.typedText = "плов 150 г и рис 200 г"
        await model.parseText()
        let first = try #require(model.rows.first)
        model.setPortion(Product(id: "1", name: "Плов"), grams: 125, id: first.id, meal: .lunch)
        model.reviewing = false
        model.remove(try #require(model.rows.last))
        try await model.recognize(nil)
        #expect(model.rows.map(\.weight) == [125])
        model.supplement()
        model.typedText = "рис 100 г"
        await model.parseText()
        #expect(model.rows.map(\.weight) == [125, 100])
        #expect(model.rows.first?.product?.id == "1")
    }

    @Test func retrySkipsAlreadySavedProductsAndKeepsMeal() async {
        let fixture = Fixture()
        let model = editor(fixture)
        model.typedText = "плов 150 г и рис 200 г"
        await model.parseText()
        #expect(!model.canSave)
        for row in model.rows {
            await model.loadCandidates(id: row.id, query: row.query, debounce: .zero)
        }
        _ = await model.save(day: "2026-12-12", collecting: false)
        #expect(model.rows.map(\.saved) == [true, false])
        #expect(model.error != nil)
        _ = await model.save(day: "2026-12-12", collecting: false)
        #expect(await fixture.savedIDs == ["плов", "рис"])
        #expect(await fixture.requestIDs == [nil])
        #expect(await fixture.confirmations.isEmpty)
        #expect(await fixture.meals == [.lunch, .lunch])
        #expect(model.error == nil)
        #expect(!model.canSave)
    }

    @Test func ambiguousOrUnrelatedCandidatesRequireExplicitChoice() {
        let candidates = [Product(id: "1", name: "рисовая каша"), Product(id: "2", name: "рис")]
        #expect(VoiceProductMatcher.bestMatch(candidates, query: "рис") == nil)
        #expect(VoiceProductMatcher.bestMatch(candidates, query: "каша")?.id == "1")
    }
}

@Test @MainActor func dictationLightsFollowSyllablesAndFadeOnStop() {
    let meter = VoiceLightMeter()
    meter.push(0.07, at: 1)
    #expect(meter.level(at: 1.1) == 0)
    meter.push(0.9, at: 2)
    let peak = meter.level(at: 2.1)
    #expect(peak > 0.7 && peak <= 1)
    meter.push(0.07, at: 2.1)
    #expect(meter.level(at: 2.2) > 0.5)
    #expect(meter.level(at: 4) < 0.01)
}
