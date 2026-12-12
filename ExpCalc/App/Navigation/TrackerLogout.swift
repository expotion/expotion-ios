import Foundation
import Observation

@MainActor
@Observable
final class TrackerLogout {
    private(set) var signingOut = false
    var pendingLogout = false

    func start(api: APIClient, disableActivity: @escaping () -> Void, finish: @escaping () -> Void) {
        guard !signingOut else { return }
        signingOut = true
        Task {
            guard await OfflineStore.shared.pendingCount(api: api) == 0 else {
                signingOut = false
                pendingLogout = true
                return
            }
            disableActivity()
            ProductSearchCache.shared.clear()
            await api.diary.signOut()
            finish()
        }
    }
}
