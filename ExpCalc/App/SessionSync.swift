import Foundation

/// SwiftUI cancels the loop when the scene deactivates or the account changes.
@MainActor
enum SessionSync {
    private static let checkInterval: Duration = .seconds(15)
    private static let recoveryWindow: Duration = .seconds(4)

    static func connectionRestored(_ session: DiarySession) async {
        guard let api = session.current else {
            if session.failure != nil { await session.start() }
            return
        }
        if await OfflineStore.shared.pendingCount(api: api) == 0 {
            NotificationCenter.default.post(name: .offlineSyncFinished, object: nil)
        } else {
            await OfflineStore.shared.sync(api: api)
        }
    }

    static func runWhileActive(_ session: DiarySession) async {
        while !Task.isCancelled {
            if ConnectionPresenter.shared.isOffline {
                let production = APIClient.usesProductionRoutes
                let origins = production ? APIRoutes.productionOrigins : [APIClient.development]
                if await ConnectionCheck.waitForRecovery(origins: origins, timeout: recoveryWindow),
                   !Task.isCancelled {
                    if production { await APIRoutes.production.networkChanged() }
                    ConnectionPresenter.shared.restored()
                }
            } else if let api = session.current, api.managedConnection {
                await OfflineStore.shared.sync(api: api)
            }
            do { try await Task.sleep(for: checkInterval) } catch { break }
        }
    }
}
