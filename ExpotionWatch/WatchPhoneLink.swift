import Foundation
import WatchConnectivity

final class WatchPhoneLink: NSObject, WatchTransport, WCSessionDelegate {
    private let session = WCSession.default
    @MainActor var onReachable: (() -> Void)?

    override init() {
        super.init()
        session.delegate = self
        session.activate()
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {}

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        Task { @MainActor [weak self] in self?.onReachable?() }
    }

    func send(_ request: WatchRequest) async throws -> WatchReply {
        if session.activationState != .activated { session.activate() }
        // The first user tap may arrive before WCSession's asynchronous activation.
        for _ in 0..<25 {
            if session.activationState == .activated && session.isReachable { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        try Task.checkCancellation()
        guard session.activationState == .activated, session.isReachable else { throw WatchIssue.phone }
        let bytes = try WatchWire.encode(request)
        let (responses, sink) = AsyncStream<Data>.makeStream(bufferingPolicy: .bufferingOldest(1))
        let timeout = Task {
            try await Task.sleep(for: .seconds(10))
            sink.finish()
        }
        defer {
            timeout.cancel()
            sink.finish()
        }
        session.sendMessageData(bytes, replyHandler: { @Sendable data in
            sink.yield(data)
            sink.finish()
        }, errorHandler: { @Sendable _ in
            sink.finish()
        })
        for await response in responses {
            try Task.checkCancellation()
            return try WatchWire.decode(WatchReply.self, from: response)
        }
        throw WatchIssue.phone
    }
}
