import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct VoiceMealEditorTests {
    private actor Fixture: VoiceFoodExtracting, VoiceCatalogReading, VoiceMealWriting {
        var requests: [String] = []
        private var blocked: CheckedContinuation<Void, Never>?
        func release() { blocked?.resume() }
        var isBlocked: Bool { blocked != nil }
        var savedIDs: [String] = []
        var meals: [MealType] = []
        private var failedOnce = false

        func extract(_ input: VoiceFoodInput) async throws -> VoiceMeal {
            switch input {
            case let .transcript(text, partial):
                requests.append(partial ? "preview" : "final")
                if partial { await withCheckedContinuation { blocked = $0 } }
                return VoiceMeal.local(text)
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

        func resolve(product: Product?, query: String) async throws -> Product {
            product ?? Product(id: query, name: query)
        }

        func record(product: Product, grams: Double, day: String, meal: MealType) async throws {
            if product.id == "рис", !failedOnce {
                failedOnce = true
                throw MealEntryError.missingProduct
            }
            savedIDs.append(product.id)
            meals.append(meal)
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
        #expect(!model.canSave(offline: true))
        let row = try #require(model.rows.first)
        await model.loadCandidates(id: row.id, query: row.query, debounce: .zero)
        await model.loadServingDetails(id: row.id)
        #expect(model.canSave(offline: true))
        guard case .collected(let items) = await model.save(day: "2026-12-12", collecting: true, offline: true) else {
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
        #expect(model.rows.first?.query == "плов")
        #expect(model.recognitionRevision == 1)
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

    @Test func retrySkipsAlreadySavedProductsAndKeepsMeal() async {
        let fixture = Fixture()
        let model = editor(fixture)
        model.typedText = "плов 150 г и рис 200 г"
        await model.parseText()
        #expect(!model.canSave(offline: true))
        _ = await model.save(day: "2026-12-12", collecting: false, offline: false)
        #expect(model.rows.map(\.saved) == [true, false])
        #expect(model.error != nil)
        _ = await model.save(day: "2026-12-12", collecting: false, offline: false)
        #expect(await fixture.savedIDs == ["плов", "рис"])
        #expect(await fixture.meals == [.lunch, .lunch])
        #expect(model.error == nil)
        #expect(!model.canSave(offline: false))
    }

    @Test func ambiguousOrUnrelatedCandidatesRequireExplicitChoice() {
        let candidates = [Product(id: "1", name: "рисовая каша"), Product(id: "2", name: "рис")]
        #expect(VoiceProductMatcher.bestMatch(candidates, query: "рис") == nil)
        #expect(VoiceProductMatcher.bestMatch(candidates, query: "каша")?.id == "1")
    }
}
