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
        private var blocked: CheckedContinuation<Void, Never>?
        func release() { blocked?.resume() }
        var isBlocked: Bool { blocked != nil }
        var savedIDs: [String] = []
        var meals: [MealType] = []
        private var failedOnce = false

        func extract(_ input: VoiceFoodInput) async throws -> VoiceMeal {
            switch input {
            case let .transcript(text, partial, requestID):
                requestIDs.append(requestID)
                requests.append(partial ? "preview" : "final")
                if partial { await withCheckedContinuation { blocked = $0 } }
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
        #expect(items.first?.0.name == "плов")
        #expect(items.first?.1 == 300)
        #expect(await fixture.savedIDs.isEmpty)
    }

    @Test func latePreviewCannotReplaceFinal() async throws {
        let fixture = Fixture()
        let model = editor(fixture)
        model.updateTranscript("рис 100 г", "", false)
        #expect(model.transcript == "рис 100 г")
        let start = ContinuousClock.now
        for i in 0...10 { model.updateLevel(0.1, now: start + .milliseconds(i * 100)) }
        let preview = Task { await model.previewIfReady(now: start + .seconds(1)) }
        for _ in 0..<1000 {
            if await fixture.isBlocked { break }
            await Task.yield()
        }
        try #require(await fixture.isBlocked)
        model.updateTranscript("плов 150 г", "", true)
        try await model.recognize(nil)
        await fixture.release()
        await preview.value
        #expect(await fixture.requests == ["preview", "final"])
        let ids = await fixture.requestIDs
        #expect(ids[0] == nil && ids[1] != nil)
        #expect(model.rows.first?.query == "плов")
        #expect(model.recognitionRevision == 1)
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
        #expect(items.map { $0.2 } == [fixture.sampleID, nil])
        _ = await model.save(day: "2026-12-12", collecting: false)
        #expect(await fixture.confirmations == [["entry-плов"]])
    }

    @Test func audioFallbackAndRestart() async throws {
        let fixture = Fixture()
        let model = editor(fixture)
        try await model.recognize(Data([1]))
        #expect(await fixture.requests == ["audio"])
        #expect(model.rows.first?.weight == 100)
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
