import Foundation
import CryptoKit

/// The digest and names are part of the v1 on-disk contract, including guest migrations.
struct AccountStorage {
    private let key: String

    init(userID: String, environment: String) {
        key = SHA256.hash(data: Data("\(environment):\(userID)".utf8))
            .map { String(format: "%02x", $0) }.joined()
    }

    func file(_ prefix: String, in directory: URL) -> URL {
        directory.appending(path: "\(prefix)-v1-\(key).json")
    }
}

/// All access stays on the owning actor. A mutation must reach disk before readers
/// can observe the updated queue. Only a missing file permits a new empty queue.
struct AccountSnapshotStore<State: Codable> {
    private let directory: URL
    private let prefix: String
    private let options: Data.WritingOptions
    private var snapshots: [URL: State] = [:]
    private var retired = Set<URL>()

    mutating func retire(_ api: any StorageIdentity) throws {
        let url = try file(api)
        retired.insert(url)
        snapshots[url] = nil
        do { try FileManager.default.removeItem(at: url) }
        catch CocoaError.fileNoSuchFile {}
    }

    init(directory: URL, prefix: String, protection: Data.WritingOptions = .completeFileProtection) {
        self.directory = directory
        self.prefix = prefix
        self.options = [.atomic, protection]
    }

    func file(_ api: any StorageIdentity) throws -> URL {
        guard let userID = api.userID, !userID.isEmpty else { throw APIError.invalidRequest }
        return AccountStorage(userID: userID, environment: api.cacheEnvironment).file(prefix, in: directory)
    }

    mutating func read(_ file: URL, default initial: @autoclosure () -> State) throws -> State {
        // A sync task may resume after deletion and still hold the old queue.
        guard !retired.contains(file) else { throw CancellationError() }
        if let snapshot = snapshots[file] { return snapshot }
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            return initial()
        }
        let snapshot = try JSONDecoder().decode(State.self, from: data)
        snapshots[file] = snapshot
        return snapshot
    }

    mutating func save(_ state: State, to file: URL) throws {
        guard !retired.contains(file) else { throw CancellationError() }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: file, options: options)
        snapshots[file] = state
    }
}

protocol StorageIdentity: Sendable {
    var userID: String? { get }
    var cacheEnvironment: String { get }
}
