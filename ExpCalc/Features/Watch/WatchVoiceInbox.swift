import UIKit
import WatchConnectivity

extension Notification.Name {
    static let watchMealChanged = Notification.Name("Expotion.watchMealChanged")
}

@MainActor
final class WatchVoiceInbox: NSObject, WCSessionDelegate {
    static let shared = WatchVoiceInbox()

    private var phone: (api: APIClient, settings: AccountSettings)?
    private var recording: WatchDictation?
    private var background = UIBackgroundTaskIdentifier.invalid

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func attach(api: APIClient, settings: AccountSettings) {
        if let old = phone, old.settings !== settings { clear() }
        phone = (api, settings)
    }

    func detach(_ settings: AccountSettings) {
        guard phone?.settings === settings else { return }
        clear()
        phone = nil
    }

    private func clear() {
        recording?.invalidate()
        recording = nil
        endWork()
    }

    // A watch message can wake the phone before a scene exists. Use only a
    // previously authenticated diary. Never create a guest to satisfy a message.
    private func currentPhone() -> (api: APIClient, settings: AccountSettings)? {
        if let phone { return phone }
        guard let stored = SessionPersistence.storedSession(), let auth = stored.auth,
              stored.deletedOwner == nil, stored.verifyingEmail == nil else { return nil }
        let api = APIClient().authenticated(auth, guestStorageID: stored.guestStorageID)
        return (api, AccountSettings(api: api))
    }

    private func day() async -> WatchReply {
        guard let (api, account) = currentPhone(), !account.deleting else { return .today(nil) }
        let date = Date.now
        let day = DiaryDay.key(date)
        guard let entries = await api.diary.cachedEntries(day),
              let goals = await api.diary.cachedGoals(day),
              !account.deleting, currentPhone()?.settings.scope == account.scope else { return .today(nil) }
        let totals = NutritionSurfaces.makeSnapshot(day: date, entries: entries, goals: goals.daily)
        return .today(WatchDay(calories: totals.calories, goal: totals.calorieGoal,
                               protein: totals.protein, fat: totals.fat, carbs: totals.carbs,
                               proteinGoal: totals.proteinGoal, fatGoal: totals.fatGoal, carbGoal: totals.carbGoal))
    }

    func receive(_ request: WatchRequest) async -> WatchReply {
        if request.command == .today { return await day() }
        if request.command == .begin, request.id != recording?.id {
            guard recording?.saving != true else { return .failure(.busy) }
            guard let (api, account) = currentPhone(), api.userID != nil else { return .failure(.phone) }
            // A watch request can launch iOS in the background before the first
            // active scene. Load the cached voice switch and quota in that case.
            if phone == nil { RemoteFeatures.shared.refresh() }
            let epoch = account.training.consentEpoch
            let check: @MainActor () throws -> Void = { [weak self] in
                guard let self, !account.deleting,
                      let current = self.phone?.settings ?? self.currentPhone()?.settings,
                      current.scope == account.scope else { throw WatchIssue.expired }
                let access = current.preferences.effective(at: .now, voiceEnabled: RemoteFeatures.shared.voiceEnabled)
                guard access.voice else { throw WatchIssue.disabled }
                guard current.aiSharingAllowed, current.trainingAllowed, let epoch,
                      current.training.consentEpoch == epoch else { throw WatchIssue.consent }
            }
            do { try check() }
            catch { return .failure(error as? WatchIssue ?? .phone) }

            clear()
            let date = Date.now
            let repository = VoiceMealRepository(api: api)
            let meal = MealType.inferred(at: date)
            let model = VoiceMealEditorModel(extractor: api.voiceRemote, catalog: repository,
                                             writer: repository, initialMeal: meal)
            model.trainingEpoch = epoch
            model.onTrainingExample = { example in
                guard (try? check()) != nil else { return }
                account.enqueueTraining(example)
            }
            let draft = WatchMealDraft(model: model, day: DiaryDay.key(date))
            let scope = account.scope
            let session = WatchDictation(id: request.id, draft: draft,
                                         meal: WatchMeal(rawValue: meal.rawValue) ?? .snack,
                                         authorize: check) {
                NotificationCenter.default.post(name: .watchMealChanged, object: scope)
            }
            session.workEnded = { [weak self, weak session] in
                guard let self, let session, self.recording === session else { return }
                self.endWork()
            }
            recording = session
        }
        guard let recording, recording.id == request.id else { return .failure(.expired) }
        let result = await recording.handle(request.command)
        guard recording === self.recording else { return .failure(.expired) }
        if result == .working, background == .invalid {
            background = UIApplication.shared.beginBackgroundTask(withName: "Watch meal") { [weak self, weak recording] in
                guard let self, let recording, self.recording === recording else { return }
                recording.invalidate(.expired)
                self.endWork()
            }
        }
        return result
    }

    private func endWork() {
        if background != .invalid {
            UIApplication.shared.endBackgroundTask(background)
            background = .invalid
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessageData data: Data,
                             replyHandler: @escaping (Data) -> Void) {
        // WatchConnectivity provides a one-shot, asynchronous callback without
        // a Sendable annotation. Hand it off exactly once to the main actor.
        nonisolated(unsafe) let respond = replyHandler
        Task { @MainActor in
            let reply: WatchReply
            if let request = try? WatchWire.decode(WatchRequest.self, from: data) {
                reply = await receive(request)
            } else {
                reply = .failure(.connection)
            }
            respond((try? WatchWire.encode(reply)) ?? Data())
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {}

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        Task { @MainActor in clear() }
    }

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
