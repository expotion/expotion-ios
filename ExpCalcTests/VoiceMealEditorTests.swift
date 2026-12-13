import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct VoiceMealEditorTests {
    private actor Fixture: VoiceFoodExtracting, VoiceCatalogReading, VoiceMealWriting {
        var requests: [String] = []
        var savedIDs: [String] = []
        var meals: [MealType] = []
        private var failedOnce = false

        func extract(_ input: VoiceFoodInput) async throws -> VoiceMeal {
            switch input {
            case let .transcript(text, partial):
                requests.append(partial ? "preview" : "final")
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

        func resolve(product: Product) async throws -> Product {
            product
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
