import Foundation

@MainActor
protocol GuestDiaryTransferring {
    func prepare(client: APIClient?, marksOwner: String?) async throws
    func merge(from source: String, to userID: String) throws
    func resetSurfaces()
}

@MainActor
struct GuestDiaryTransfer: GuestDiaryTransferring {
    let defaults: UserDefaults
    let environment: String

    func prepare(client: APIClient?, marksOwner: String?) async throws {
        if let client, await OfflineStore.shared.pendingCount(api: client) > 0 {
            await OfflineStore.shared.sync(api: client)
            guard await OfflineStore.shared.pendingCount(api: client) == 0 else {
                throw APIError.failed(status: 409, message: "Дождитесь синхронизации дневника перед входом.")
            }
        }
        if let id = marksOwner, defaults === UserDefaults.standard {
            await HomeActionsHandler.flushMarks(userID: id)
            if HomeData.load()?.pendingMarks?.isEmpty == false {
                throw APIError.failed(status: 503, message: "Не удалось сохранить отметки рутины. Повторите вход.")
            }
        }
    }

    func merge(from source: String, to userID: String) throws {
        try DiaryCache.mergeGuest(guestID: source, userID: userID, environment: environment)
        try GuestWater.merge(guestID: source, userID: userID, defaults: defaults)
    }

    func resetSurfaces() {
        guard defaults === UserDefaults.standard else { return }
        ProductSearchCache.shared.clear()
        NutritionSurfaces().signOut()
        defaults.set(false, forKey: "expcalc.nutritionActivity.enabled")
    }
}
