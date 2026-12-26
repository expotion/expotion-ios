import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class RecordDeletionUndo {
    enum ID: Hashable {
        case meal(String)
        case weight(String)
        case water(UUID)
    }

    struct Banner {
        let title: String
        let deadline: Date
        let interval: TimeInterval
    }

    private var pending: [ID: () async throws -> Void] = [:]
    // Keep saved deletions hidden from diary and chart snapshots until the session ends.
    private var hidden: Set<ID> = []
    private var timer: Task<Void, Never>?
    private let duration: Duration?
    private(set) var banner: Banner?
    private(set) var failure: String?

    init(duration: Duration? = nil) {
        self.duration = duration
    }

    func isHidden(_ id: ID) -> Bool {
        hidden.contains(id)
    }

    func schedule(_ id: ID, title: String, commit: @escaping () async throws -> Void) {
        guard hidden.insert(id).inserted else { return }
        pending[id] = commit
        let needsReadingTime = UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning ||
            UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory
        let duration = self.duration ?? .seconds(needsReadingTime ? 15 : 5)
        let seconds = duration.components
        let interval = Double(seconds.seconds) + Double(seconds.attoseconds) / 1e18
        let deadline = Date.now.addingTimeInterval(interval)
        banner = Banner(title: pending.count == 1 ? title : L("Удалено записей: %lld", pending.count), deadline: deadline, interval: interval)
        timer?.cancel()
        timer = Task {
            do { try await Task.sleep(for: duration) }
            catch { return }
            await commitPending()
        }
    }

    func undo() {
        timer?.cancel()
        timer = nil
        hidden.subtract(pending.keys)
        pending.removeAll()
        banner = nil
    }

    func dismissFailure() {
        failure = nil
    }

    func finishBeforeLogin() async {
        if let timer, pending.isEmpty { await timer.value }
        timer?.cancel()
        await commitPending()
    }

    private func commitPending() async {
        let deletions = pending
        pending.removeAll()
        banner = nil
        for (id, commit) in deletions {
            do {
                try await commit()
            } catch {
                hidden.remove(id)
                if let message = ConnectionRegion.inlineMessage(for: error) { failure = message }
            }
        }
    }
}
