import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct RecordDeletionUndoTests {
    @Test
    func undoRestoresAllPendingRecordsWithoutCallingDelete() async throws {
        let undo = RecordDeletionUndo(duration: .milliseconds(50))
        let water = RecordDeletionUndo.ID.water(UUID())
        let meal = RecordDeletionUndo.ID.meal("meal")
        var committed = Set<RecordDeletionUndo.ID>()

        undo.schedule(water, title: "Вода") { committed.insert(water) }
        undo.schedule(meal, title: "Питание") { committed.insert(meal) }
        #expect(undo.isHidden(water))
        #expect(undo.isHidden(meal))
        #expect(undo.banner?.title == "Удалено записей: 2")

        undo.undo()
        try await Task.sleep(for: .milliseconds(100))

        #expect(committed.isEmpty)
        #expect(!undo.isHidden(water))
        #expect(!undo.isHidden(meal))
        #expect(undo.banner == nil)
    }

    @Test
    func expirationCommitsOnceAndRestoresAFailedDeletion() async throws {
        struct DeleteFailure: Error {}
        let undo = RecordDeletionUndo(duration: .milliseconds(10))
        let weight = RecordDeletionUndo.ID.weight("weight")
        let meal = RecordDeletionUndo.ID.meal("meal")
        var commitCount = 0

        undo.schedule(weight, title: "Вес") { commitCount += 1 }
        undo.schedule(weight, title: "Вес") { commitCount += 1 }
        undo.schedule(meal, title: "Питание") { throw DeleteFailure() }

        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        while undo.failure == nil, clock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(commitCount == 1)
        #expect(undo.isHidden(weight))
        #expect(!undo.isHidden(meal))
        #expect(undo.banner == nil)
        #expect(undo.failure != nil)
    }
}
