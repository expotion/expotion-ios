import Foundation

@MainActor
protocol GuestDiaryTransferring {
    func prepare(client: APIClient?, marksOwner: String?) async throws
    func merge(from source: String, to userID: String) throws
    func resetSurfaces()
    func eraseDeletedAccount(userID: String) async throws
}

@MainActor
struct GuestDiaryTransfer: GuestDiaryTransferring {
    let defaults: UserDefaults
    let environment: String

    func prepare(client: APIClient?, marksOwner: String?) async throws {
        if let client, await OfflineStore.shared.pendingCount(api: client) > 0 {
            await OfflineStore.shared.sync(api: client)
            guard await OfflineStore.shared.pendingCount(api: client) == 0 else {
                throw APIError.failed(status: 409, message: L("Дождитесь синхронизации дневника перед входом."))
            }
        }
        if let id = marksOwner, defaults === UserDefaults.standard {
            await HomeActionsHandler.flushMarks(userID: id)
            if HomeData.load()?.pendingMarks?.isEmpty == false {
                throw APIError.failed(status: 503, message: L("Не удалось сохранить отметки рутины. Повторите вход."))
            }
        }
    }

    func merge(from source: String, to userID: String) throws {
        try DiaryCache.mergeGuest(guestID: source, userID: userID, environment: environment)
        try GuestWater.merge(guestID: source, userID: userID, defaults: defaults)
        if source != userID { TrainingDelivery.erase(scope: environment + "." + source, defaults: defaults) }
    }

    func eraseDeletedAccount(userID: String) async throws {
        TrainingDelivery.erase(scope: environment + "." + userID, defaults: defaults)
        struct Owner: StorageIdentity {
            let userID: String?
            let cacheEnvironment: String
        }
        let owner = Owner(userID: userID, cacheEnvironment: environment)
        if defaults === UserDefaults.standard {
            await SupportChatView.removeData(accountID: "\(environment).\(userID)")
        }
        try await OfflineStore.shared.retire(owner)
        try await OfflineMetrics.shared.retire(owner)
        try await OfflineRecipes.shared.retire(owner)
        try await LocalCatalog.shared.retire(owner)
        let account = AccountStorage(userID: userID, environment: environment)
        for file in [
            account.file("diary", in: .cachesDirectory),
            account.file("meal-types", in: .applicationSupportDirectory),
            account.file("product-servings", in: .applicationSupportDirectory),
            account.file("goal-context", in: URL.applicationSupportDirectory.appending(path: "GoalContexts"))
        ] {
            do { try FileManager.default.removeItem(at: file) }
            catch CocoaError.fileNoSuchFile {}
        }
        let water = WaterKeys(userID: userID)
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(water.entriesPrefix) {
            defaults.removeObject(forKey: key)
        }
        defaults.removeObject(forKey: water.goal)
        defaults.removeObject(forKey: "expotion.features.\(environment).\(userID)")
        defaults.removeObject(forKey: "expcalc.goalSetup.dismissed.\(environment).\(userID)")
    }

    func resetSurfaces() {
        guard defaults === UserDefaults.standard else { return }
        ProductSearchCache.shared.clear()
        NutritionSurfaces().signOut()
        defaults.set(false, forKey: "expcalc.nutritionActivity.enabled")
    }
}
