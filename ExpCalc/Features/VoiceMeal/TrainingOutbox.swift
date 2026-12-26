import CryptoKit
import Foundation

/// Each request is replaceable independently. A damaged record cannot discard the rest.
@MainActor
struct TrainingOutbox {
    private struct Record: Codable {
        let queuedAt: Date
        let sample: TrainingExample
    }

    private static let retention: TimeInterval = 30 * 24 * 60 * 60
    private let directory: URL
    private let now: () -> Date

    init(scope: String, root: URL? = nil, now: @escaping () -> Date = { .now }) {
        let key = SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
        directory = (root ?? .applicationSupportDirectory)
            .appending(path: "VoiceTrainingOutbox").appending(path: key)
        self.now = now
    }

    func save(_ sample: TrainingExample) throws {
        var folder = directory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try folder.setResourceValues(attributes)

        var file = url(sample.requestId)
        let date = now()
        // Adding the user's corrections or retrying must not extend retention.
        let previous = try read(file)
        let record = Record(queuedAt: previous?.queuedAt ?? date, sample: sample)
        guard date.timeIntervalSince(record.queuedAt) < Self.retention else {
            try remove(sample.requestId)
            return
        }
        try JSONEncoder().encode(record).write(to: file, options: [.atomic, .completeFileProtection])
        try file.setResourceValues(attributes)
    }

    func pending() throws -> [TrainingExample] {
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
        let date = now()
        var records = [Record]()
        for file in files where file.pathExtension == "json" {
            guard let record = try read(file) else { continue }
            if date.timeIntervalSince(record.queuedAt) >= Self.retention {
                try remove(record.sample.requestId)
            } else {
                records.append(record)
            }
        }
        return records.sorted {
            if $0.queuedAt == $1.queuedAt {
                return $0.sample.requestId.uuidString < $1.sample.requestId.uuidString
            }
            return $0.queuedAt < $1.queuedAt
        }.map(\.sample)
    }

    func removeIfUnchanged(_ sample: TrainingExample) throws {
        if try read(url(sample.requestId))?.sample.generation == sample.generation {
            try remove(sample.requestId)
        }
    }

    func remove(_ id: UUID) throws {
        try discard(url(id))
    }

    func clear() throws {
        try discard(directory)
    }

    private func url(_ id: UUID) -> URL {
        directory.appending(path: id.uuidString + ".json")
    }

    private func read(_ file: URL) throws -> Record? {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
        // Propagate I/O failures (e.g. locked device), only discard unreadable JSON.
        if let record = try? JSONDecoder().decode(Record.self, from: data),
           url(record.sample.requestId).lastPathComponent == file.lastPathComponent {
            return record
        }
        try discard(file)
        return nil
    }

    private func discard(_ file: URL) throws {
        do { try FileManager.default.removeItem(at: file) }
        catch CocoaError.fileNoSuchFile {}
    }
}
