import Foundation
import Testing
@testable import ExpCalc

@Suite(.serialized) struct OfflineStoreTests {
    @Test func recoverAndSyncAfterCacheClear() async throws {
        let api = SimulatorFixtures.api
        let date = "2024-01-03"
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = OfflineStore(directory: directory)
        let draft = ProductDraft(name: "Рис " + UUID().uuidString, caloriesPer100g: 140,
                                 proteinPer100g: 3, fatPer100g: 2, carbsPer100g: 24)
        let product = try await store.create(draft, api: api)
        let row = try await store.insert(productID: product.id, grams: 100, date: date, meal: .lunch, api: api)
        _ = try await store.edit(id: row.id, grams: 155, productID: nil, meal: .dinner, api: api)
        try await LocalCatalog.shared.clear(api: api)
        let restored = OfflineStore(directory: directory)
        let other = APIClient(userID: "different")
        #expect(await restored.pendingCount(api: other) == 0)
        #expect(await restored.pendingCount(api: api) == 3)
        let before = try await restored.merged([], from: date, to: date, api: api)
        #expect(before.count == 1 && before.first?.grams == 155)
        await restored.sync(api: api)
        #expect(await restored.pendingCount(api: api) == 0)
        await restored.sync(api: api)
        let after = try await api.onlineOnly.diaryRepository.entries(date: date).filter { $0.product.name == draft.name }
        #expect(after.count == 1 && after.first?.grams == 155 && after.first?.mealType == .dinner)
    }

    @Test func offlineRemovalSurvivesRestart() async throws {
        let api = SimulatorFixtures.api
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = OfflineStore(directory: directory)
        let date = "2025-02-02"
        let row = Entry(id: UUID().uuidString, grams: 100, date: date, product: Product(id: "p", name: "Рис"))
        _ = try await api.diary.entries(date) { [row] in [row] }
        try await store.remove(id: row.id, date: date, api: api)
        let restored = OfflineStore(directory: directory)
        #expect(try await restored.merged([row], from: date, to: date, api: api).isEmpty)
    }

    @Test func localVoiceQuantities() {
        let meal = VoiceMeal.local("Я съел рис 150 г, 2 порции супа и 0,5 кг картофеля")
        #expect(meal.items.map(\.name) == ["рис", "супа", "картофеля"])
        #expect(meal.items.map(\.grams) == [150, nil, 500])
        #expect(meal.items[1].quantity == 2 && meal.items[1].unit == "portion")
    }

    @Test func retryUntilDeadlineOrSuccess() async {
        let origin = APIClient.development
        let clock = ContinuousClock()
        let start = clock.now
        let ok = await ConnectionCheck.waitForRecovery(origins: [origin], timeout: .milliseconds(90),
                                                       interval: .milliseconds(20)) { _ in false }
        #expect(!ok)
        #expect(clock.now - start >= .milliseconds(90))
        #expect(ConnectionCheck.seconds == 25)
        let ready = await ConnectionCheck.waitForRecovery(origins: [origin]) { _ in true }
        #expect(ready)
    }
}
