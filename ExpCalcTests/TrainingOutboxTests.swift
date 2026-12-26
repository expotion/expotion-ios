import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct TrainingOutboxTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private func example(_ text: String, id: UUID = UUID()) -> TrainingExample {
        TrainingExample(requestId: id, transcript: text, items: [])
    }

    @Test func isolatedScopesAndIdempotentDelivery() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let guest = TrainingOutbox(scope: "../account", root: root)
        let account = TrainingOutbox(scope: "account", root: root)
        let sample = example("rice")
        #expect(try guest.pending().isEmpty)
        try guest.remove(sample.requestId)
        try guest.clear()
        try guest.save(sample)
        try guest.save(example("rice 100 g", id: sample.requestId))
        let restored = TrainingOutbox(scope: "../account", root: root)
        #expect(try restored.pending().map(\.transcript) == ["rice 100 g"])
        #expect(try account.pending().isEmpty)
        try account.save(example("milk", id: sample.requestId))
        try guest.clear()
        #expect(try restored.pending().isEmpty)
        #expect(try account.pending().map(\.transcript) == ["milk"])
        try account.remove(sample.requestId)
        try account.remove(sample.requestId)
        #expect(try account.pending().isEmpty)
    }

    @Test func retryDoesNotRestartThirtyDays() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let first = example("rice")
        let second = example("milk")
        try TrainingOutbox(scope: "A", root: root, now: { start }).save(first)
        let day: TimeInterval = 86400
        let later = TrainingOutbox(scope: "A", root: root, now: { start.addingTimeInterval(29 * day) })
        try later.save(second)
        try later.save(first)
        #expect(try later.pending().map(\.requestId) == [first.requestId, second.requestId])
        let final = TrainingOutbox(scope: "A", root: root, now: { start.addingTimeInterval(30 * day) })
        #expect(try final.pending().map(\.requestId) == [second.requestId])
        #expect(try later.pending().map(\.requestId) == [second.requestId])
    }

    @Test func corruptRecordIsRemovedIndependently() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let queue = TrainingOutbox(scope: "a/b", root: root)
        let good = example("rice")
        let broken = example("milk")
        try queue.save(good)
        try queue.save(broken)
        let base = root.appending(path: "VoiceTrainingOutbox")
        let directories = try FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)
        let folder = try #require(directories.first)
        #expect(folder.lastPathComponent.count == 64)
        let file = folder.appending(path: broken.requestId.uuidString + ".json")
        #expect(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        try Data("{".utf8).write(to: file)
        #expect(try queue.pending().map(\.requestId) == [good.requestId])
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}
