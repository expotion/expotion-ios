#if DEBUG
import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct WatchVoiceTests {
    private final class Microphone: WatchRecordingSource {
        var feed: (@MainActor @Sendable (Data, Float) -> Void)?
        var interruption: (@MainActor @Sendable () -> Void)?
        var active = false

        func start(onFrame: @escaping @MainActor @Sendable (Data, Float) -> Void,
                   onFailure: @escaping @MainActor @Sendable () -> Void) async throws {
            active = true
            feed = onFrame
            interruption = onFailure
        }

        func stop() { active = false }
    }

    private final class Phone: WatchTransport {
        var repository = WatchMealDraftTests.Fixture([
            VoiceMealItem(name: "Рис", grams: 150, cookingMethod: nil, quantity: nil, unit: nil),
            VoiceMealItem(name: "Плов", grams: nil, cookingMethod: nil, quantity: nil, unit: nil)
        ])
        var dictation: WatchDictation?
        var forbidden: WatchIssue?
        var updates = 0
        var packets = [Int]()
        var loseFirstAudioReply = false
        var loseSearchRequest = false
        var loseFinishResponse = false
        var loseSaveResponse = false
        var loseSaveRequest = false
        var emptySnapshots = 0
        var saveRequests = 0
        var samples = [Float]()
        var final = "Рис и плов"

        func send(_ request: WatchRequest) async throws -> WatchReply {
            let input = try WatchWire.decode(WatchRequest.self, from: WatchWire.encode(request))
            if input.command == .begin {
                if let forbidden { return .failure(forbidden) }
                let model = VoiceMealEditorModel(extractor: repository, catalog: repository,
                                                 writer: repository, initialMeal: .lunch)
                let draft = WatchMealDraft(model: model, day: "2026-12-26")
                dictation = WatchDictation(
                    id: input.id, draft: draft, meal: .lunch,
                    authorize: { [weak self] in if let reason = self?.forbidden { throw reason } },
                    changed: { [weak self] in self?.updates += 1 },
                    recognize: { [weak self] stream, report in
                        for await frame in stream {
                            self?.samples.append(contentsOf: frame)
                            report("Рис", "", false)
                        }
                        report(self?.final ?? "", "", true)
                    }
                )
            }
            if input.command == .today {
                if emptySnapshots > 0 {
                    emptySnapshots -= 1
                    return .today(nil)
                }
                let snapshot = WatchDay(calories: 100, goal: 1800, protein: 7.5, fat: 4, carbs: 8.5,
                                        proteinGoal: 135, fatGoal: 60, carbGoal: 225)
                return try WatchWire.decode(WatchReply.self, from: WatchWire.encode(WatchReply.today(snapshot)))
            }
            guard let dictation, dictation.id == input.id else { return .failure(.expired) }
            if case .search = input.command, loseSearchRequest { throw WatchIssue.phone }
            if case let .audio(_, bytes) = input.command { packets.append(bytes.count) }
            if case .save = input.command, loseSaveRequest { throw WatchIssue.phone }
            let reply = await dictation.handle(input.command)
            if case .audio = input.command, loseFirstAudioReply {
                loseFirstAudioReply = false
                throw WatchIssue.phone
            }
            if case .finish = input.command, loseFinishResponse { throw WatchIssue.phone }
            if case .save = input.command {
                saveRequests += 1
                if loseSaveResponse { throw WatchIssue.phone }
            }
            return try WatchWire.decode(WatchReply.self, from: WatchWire.encode(reply))
        }
    }

    private func wait(until done: () -> Bool) async throws {
        let limit = ContinuousClock.now.advanced(by: .seconds(4))
        while !done(), ContinuousClock.now < limit { try await Task.sleep(for: .milliseconds(5)) }
        try #require(done())
    }

    @Test func audioReviewAndLostConfirmationRoundTrip() async throws {
        let mic = Microphone(), phone = Phone()
        let model = WatchVoiceModel(phone: phone, mic: mic)
        model.refresh()
        try await wait { model.today?.goal == 1800 }
        #expect(model.today?.protein == 7.5)
        #expect(model.today?.proteinGoal == 135)
        #expect(model.today?.fat == 4)
        #expect(model.today?.carbs == 8.5)
        model.start()
        try await wait { model.phase == .recording }
        mic.feed?(Data([0, 128, 0, 64]) + Data(repeating: 0, count: 40_012), 0.9)
        model.stop()
        try await wait { model.phase == .review }
        #expect(!mic.active)
        #expect(phone.packets == [32_000, 8016])
        #expect(phone.samples.count == 20_008)
        #expect(phone.samples.prefix(2) == [-1, 0.5])
        #expect(await phone.repository.requests == ["Рис и плов"])
        #expect(await phone.repository.records.isEmpty)
        #expect(!model.canSave)
        try #require(model.rows.count == 2)
        model.remove(model.rows[1].id)
        model.setWeight(200, for: model.rows[0].id)
        model.meal = .dinner
        #expect(model.canSave)
        phone.loseSaveResponse = true
        model.save()
        model.save()
        try await wait { model.issue == .unknownSave }
        model.retry()
        try await wait { model.phase == .saved }
        #expect(phone.saveRequests == 1)
        #expect(await phone.repository.records == ["2026-12-26 dinner Рис 200.0"])
        #expect(phone.updates == 1)
        #expect(model.addedCalories == 260)
        let replay = await phone.dictation?.handle(.save(revision: 1, meal: .snack, portions: []))
        #expect(replay == .saved(calories: 260))
        #expect(await phone.repository.records.count == 1)
    }

    @Test func dailyTotalsComeFromTheCurrentDiaryEvenWhenVoiceIsOff() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let url = try #require(URL(string: "https://fixture.invalid"))
        let api = APIClient(baseURL: url, userID: suite)
        let account = AccountSettings(api: api, defaults: defaults)
        let inbox = WatchVoiceInbox()
        inbox.attach(api: api, settings: account)
        let today = WatchRequest(id: UUID(), command: .today)
        let begin = WatchRequest(id: UUID(), command: .begin)
        #expect(await inbox.receive(today) == .today(nil))
        #expect(await inbox.receive(begin) == .failure(.consent))
        account.setAISharing(true)
        #expect(await inbox.receive(begin) == .failure(.consent))
        account.set(\.voice, false)
        #expect(await inbox.receive(begin) == .failure(.disabled))
        let key = DiaryDay.key(.now)
        let entry = Entry(id: "one", grams: 150, date: key,
                          product: Product(id: "p", name: "Гречка", caloriesPer100g: 110,
                                           proteinPer100g: 4, fatPer100g: 1, carbsPer100g: 21))
        _ = try await api.diary.entries(key) { [entry] }
        let goals = Goals(cal: 2000, prot: 150, fat: 67, carb: 250)
        await api.diary.savedGoals(goals, today: key)
        let total = WatchDay(calories: 165, goal: 2000, protein: 6, fat: 1.5, carbs: 31.5,
                             proteinGoal: 150, fatGoal: 67, carbGoal: 250)
        #expect(await inbox.receive(today) == .today(total))
        let other = APIClient(baseURL: url, userID: UUID().uuidString)
        inbox.attach(api: other, settings: AccountSettings(api: other, defaults: defaults))
        #expect(await inbox.receive(today) == .today(nil))
        await api.diary.signOut()
        await other.diary.signOut()
    }

    @Test func simultaneousColdStartRetriesTheEmptySnapshot() async throws {
        let phone = Phone()
        let model = WatchVoiceModel(phone: phone, mic: Microphone())
        phone.emptySnapshots = 1
        model.refresh()
        try await wait { model.today?.calories == 100 }
        #expect(model.today?.fatGoal == 60)
        model.background()
        model.phoneReached()
        await Task.yield()
        #expect(model.today == nil)
        model.activate()
        try await wait { model.today?.calories == 100 }
    }

    @Test func missingFinishReplyRetrievesTheSameRecognition() async throws {
        let mic = Microphone(), phone = Phone()
        let model = WatchVoiceModel(phone: phone, mic: mic)
        model.start()
        try await wait { mic.active }
        mic.feed?(Data(repeating: 0, count: WatchWire.minBytes), 0.6)
        phone.loseFinishResponse = true
        model.stop()
        try await wait { model.issue == .pendingReview }
        let original = phone.dictation
        phone.loseFinishResponse = false
        model.retry()
        try await wait { model.phase == .review }
        #expect(!mic.active)
        #expect(phone.dictation === original)
        #expect(phone.packets == [WatchWire.minBytes])
        #expect(await phone.repository.requests == ["Рис и плов"])
        #expect(await phone.repository.records.isEmpty)
        model.cancel()
    }

    @Test func undeliveredSaveKeepsEditedPortionAndMealUntilUserConfirmsAgain() async throws {
        let mic = Microphone(), phone = Phone()
        let model = WatchVoiceModel(phone: phone, mic: mic)
        model.start()
        try await wait { mic.active }
        mic.feed?(Data(repeating: 0, count: WatchWire.minBytes), 0.6)
        model.stop()
        try await wait { model.phase == .review }
        try #require(model.rows.count == 2)
        model.remove(model.rows[1].id)
        model.setWeight(212.5, for: model.rows[0].id)
        model.meal = .snack
        let edits = model.rows
        phone.loseSaveRequest = true
        model.save()
        try await wait { model.issue == .unknownSave }
        phone.loseSaveRequest = false
        model.retry()
        try await wait { model.phase == .review }
        #expect(model.rows == edits)
        #expect(model.meal == .snack)
        #expect(model.issue == .save)
        #expect(await phone.repository.records.isEmpty)
        model.save()
        try await wait { model.phase == .saved }
        #expect(await phone.repository.records == ["2026-12-26 snack Рис 212.5"])
    }

    @Test func expiredSaveStatusDoesNotInviteASecondWrite() async throws {
        let mic = Microphone(), phone = Phone()
        let model = WatchVoiceModel(phone: phone, mic: mic)
        model.start()
        try await wait { mic.active }
        mic.feed?(Data(repeating: 0, count: WatchWire.minBytes), 0.4)
        model.stop()
        try await wait { model.phase == .review }
        try #require(model.rows.count == 2)
        model.remove(model.rows[1].id)
        phone.loseSaveRequest = true
        model.save()
        try await wait { model.issue == .unknownSave }
        phone.dictation?.invalidate(.expired)
        model.retry()
        try await wait { model.issue == .checkDiary }
        model.retry()
        #expect(model.phase == .failed)
        #expect(phone.saveRequests == 0)
    }

    @Test func consentRequiredBeforeMicrophoneAndBeforeExtraction() async throws {
        let mic = Microphone(), phone = Phone()
        let model = WatchVoiceModel(phone: phone, mic: mic)
        phone.forbidden = .consent
        model.start()
        try await wait { model.issue == .consent }
        #expect(!mic.active)
        #expect(phone.dictation == nil)
        phone.forbidden = nil
        model.retry()
        try await wait { mic.active }
        mic.feed?(Data(repeating: 0, count: 18_000), 0.5)
        try await wait { !phone.packets.isEmpty }
        phone.forbidden = .disabled
        model.stop()
        try await wait { model.phase == .failed }
        #expect(model.issue == .disabled)
        #expect(await phone.repository.requests.isEmpty)
    }

    @Test func explicitCancelReleasesMicAndIgnoresLateFrames() async throws {
        let mic = Microphone(), phone = Phone()
        let model = WatchVoiceModel(phone: phone, mic: mic)
        model.start()
        try await wait { mic.active }
        let late = mic.feed
        mic.feed?(Data(repeating: 0, count: 4000), 0.2)
        model.background()
        #expect(mic.active)
        #expect(model.phase == .recording)
        model.activate()
        model.cancel()
        late?(Data(repeating: 0, count: 25_000), 0.8)
        try await wait { phone.dictation?.completed == true }
        #expect(!mic.active)
        #expect(model.phase == .idle)
        #expect(model.levels.isEmpty)
        #expect(phone.packets.isEmpty)
        #expect(await phone.repository.requests.isEmpty)
    }

    @Test func wristDownLostAcknowledgementAndNewFramesPreserveOneRecording() async throws {
        let mic = Microphone(), phone = Phone()
        let model = WatchVoiceModel(phone: phone, mic: mic)
        phone.loseFirstAudioReply = true
        model.start()
        try await wait { mic.active }
        let session = phone.dictation
        let bytes = WatchWire.minBytes
        mic.feed?(Data(repeating: 0, count: bytes), 0.4)
        try await wait { model.waitingForPhone }
        model.background()
        mic.feed?(Data(repeating: 1, count: bytes + 400), 0.7)
        #expect(model.phase == .recording)
        #expect(mic.active)
        try await wait { phone.packets.count == 3 && !model.waitingForPhone }
        model.activate()
        #expect(phone.dictation === session)
        mic.feed?(Data(repeating: 0, count: 200), 0.2)
        model.stop()
        try await wait { model.phase == .review }
        #expect(!mic.active)
        #expect(phone.packets == [bytes, bytes, bytes + 400, 200])
        #expect(phone.samples.count == bytes + 300)
        #expect(phone.samples.prefix(bytes / 2).allSatisfy { $0 == 0 })
        #expect(phone.samples[bytes / 2] != 0)
        #expect(await phone.repository.requests == ["Рис и плов"])
        #expect(await phone.repository.records.isEmpty)
        model.cancel()
    }

    @Test func interruptionFinishesOnlyTheAlreadySpokenPart() async throws {
        let mic = Microphone(), phone = Phone()
        let model = WatchVoiceModel(phone: phone, mic: mic)
        model.start()
        try await wait { mic.active }
        mic.feed?(Data(repeating: 0, count: 18_000), 0.6)
        model.background()
        mic.interruption?()
        mic.feed?(Data(repeating: 0, count: 20_000), 0.8)
        mic.interruption?()
        try await wait { model.phase == .review }
        #expect(!mic.active)
        model.activate()
        #expect(phone.samples.count == 9_000)
        #expect(model.phase == .review)
        #expect(await phone.repository.records.isEmpty)
        model.cancel()
    }

    @Test func boundedRecordingStopsEvenIfDisplayIsOff() async throws {
        let mic = Microphone(), phone = Phone()
        let model = WatchVoiceModel(phone: phone, mic: mic)
        model.start()
        try await wait { mic.active }
        model.background()
        mic.feed?(Data(repeating: 0, count: WatchWire.maxBytes + 2), 0.5)
        #expect(!mic.active)
        try await wait { model.phase == .review }
        #expect(phone.samples.count == WatchWire.maxBytes / 2)
        #expect(await phone.repository.requests.count == 1)
        #expect(await phone.repository.records.isEmpty)
        model.activate()
        model.cancel()
    }

    @Test func chooseAnUnknownProductAndItsServingsBeforeCommittingToDiary() async throws {
        let mic = Microphone(), phone = Phone()
        phone.repository = WatchMealDraftTests.Fixture([
            VoiceMealItem(name: "лепёшки", grams: nil, cookingMethod: nil, quantity: 2, unit: "piece")
        ], products: [
            "лепёшки": [Product(id: "thin", name: "Лепёшка тонкая", caloriesPer100g: 250),
                        Product(id: "rye", name: "Лепёшка ржаная", caloriesPer100g: 200,
                                serving: ProductServing(key: "piece", quantity: 2, grams: 120))]
        ])
        let model = WatchVoiceModel(phone: phone, mic: mic)
        model.start()
        try await wait { mic.active }
        mic.feed?(Data(repeating: 0, count: 18_000), 0.5)
        model.stop()
        try await wait { model.phase == .review }
        let unknown = try #require(model.rows.first)
        #expect(unknown.kcalPer100 == nil)
        #expect(!model.canSave)
        #expect(try await model.search(rowID: unknown.id, query: " ").isEmpty)
        #expect(try await model.search(rowID: unknown.id, query: "неизвестно").isEmpty)
        phone.loseSearchRequest = true
        await #expect(throws: WatchIssue.phone) { try await model.search(rowID: unknown.id, query: "хлеб") }
        phone.loseSearchRequest = false
        let options = try await model.search(rowID: unknown.id, query: "   лепёшки  ")
        #expect(options.map(\.name) == ["Лепёшка тонкая", "Лепёшка ржаная"])
        let choice = try #require(options.last)
        let item = try await model.details(rowID: unknown.id, choiceID: choice.id)
        #expect(item.grams == 120)
        #expect(item.servings.first?.grams == 60)
        #expect(model.rows == [unknown])
        #expect(await phone.repository.records.isEmpty)
        model.apply(item, grams: 90, for: unknown.id)
        #expect(model.canSave)
        #expect(model.rows.first?.choiceID == choice.id)
        #expect(model.rows.first?.kcalPer100 == 200)
        #expect(model.rows.first?.grams == 90)
        model.meal = .breakfast
        model.save()
        try await wait { model.phase == .saved }
        #expect(model.addedCalories == 180)
        #expect(await phone.repository.records == ["2026-12-26 breakfast rye 90.0"])
        #expect(await phone.repository.requests.count == 1)
        #expect(phone.saveRequests == 1)
    }

    @Test func dismissingASecondSearchPreservesTheConfirmedChoiceAfterManyPreviews() async throws {
        let mic = Microphone(), phone = Phone()
        phone.repository = WatchMealDraftTests.Fixture([
            VoiceMealItem(name: "неизвестно", grams: 75, cookingMethod: nil, quantity: nil, unit: nil)
        ])
        let model = WatchVoiceModel(phone: phone, mic: mic)
        model.start()
        try await wait { mic.active }
        mic.feed?(Data(repeating: 0, count: 18_000), 0.5)
        model.stop()
        try await wait { model.phase == .review }
        let id = try #require(model.rows.first?.id)
        let result = try await model.search(rowID: id, query: "тост")
        let toast = try #require(result.first)
        model.apply(toast, grams: 80, for: id, query: "тост")
        for index in 1...30 {
            let more = try await model.search(rowID: id, query: "вариант \(index)")
            _ = try await model.details(rowID: id, choiceID: try #require(more.first?.id))
        }
        #expect(model.rows.first?.query == "тост")
        #expect(model.rows.first?.choiceID == toast.id)
        #expect(await phone.repository.records.isEmpty)
        model.meal = .lunch
        model.save()
        try await wait { model.phase == .saved }
        #expect(await phone.repository.records == ["2026-12-26 lunch тост 80.0"])
    }

    @Test func manualGramsAndCorrectedQuerySurviveReselectionAndPartialSave() async throws {
        let mic = Microphone(), phone = Phone()
        phone.repository = WatchMealDraftTests.Fixture([
            VoiceMealItem(name: "рис", grams: 180, cookingMethod: nil, quantity: nil, unit: nil),
            VoiceMealItem(name: "сок", grams: 120, cookingMethod: nil, quantity: nil, unit: nil)
        ], failOnce: "хлеб")
        let model = WatchVoiceModel(phone: phone, mic: mic)
        model.start()
        try await wait { mic.active }
        mic.feed?(Data(repeating: 0, count: 18_000), 0.5)
        model.stop()
        try await wait { model.phase == .review }
        let id = try #require(model.rows.first?.id)
        model.setWeight(245, for: id)
        let rice = try await model.search(rowID: id, query: "рис")
        let original = try #require(rice.first)
        #expect(original.grams == 180)
        let updated = model.rows[0]
        #expect(WatchPortionScale.resolvedWeight(edited: model.editedWeight(for: updated), original: updated,
                                                choice: original, details: original) == 245)
        let breadResults = try await model.search(rowID: id, query: "хлеб")
        let bread = try #require(breadResults.first)
        model.apply(bread, grams: 63, for: id, query: "хлеб")
        model.meal = .lunch
        model.save()
        try await wait { model.phase == .review && model.issue == .save }
        #expect(model.rows[0].query == "хлеб")
        #expect(model.editedWeight(for: model.rows[0]) == 63)
        #expect(model.rows[1].saved)
        model.save()
        try await wait { model.phase == .saved }
        #expect(await phone.repository.records == ["2026-12-26 lunch сок 120.0", "2026-12-26 lunch хлеб 63.0"])
    }

    @Test func newCatalogReadsRespectAccessAndRejectWrongRevision() async throws {
        let mic = Microphone(), phone = Phone()
        let model = WatchVoiceModel(phone: phone, mic: mic)
        model.start()
        try await wait { mic.active }
        mic.feed?(Data(repeating: 0, count: 18_000), 0.5)
        model.stop()
        try await wait { model.phase == .review }
        let row = try #require(model.rows.first)
        let wrong = await phone.dictation?.handle(.search(revision: 0, rowID: row.id, query: "крупа"))
        #expect(wrong == .failure(.expired))
        #expect(try await model.details(rowID: row.id, choiceID: nil).servings.first?.grams == 150)
        phone.forbidden = .consent
        await #expect(throws: WatchIssue.consent) { try await model.search(rowID: row.id, query: "рис") }
        #expect(model.phase == .failed)
        #expect(model.rows.isEmpty)
        #expect(await phone.repository.records.isEmpty)
    }

    @Test func noTranscriptNeverUploadsAudio() async throws {
        let mic = Microphone(), phone = Phone()
        let model = WatchVoiceModel(phone: phone, mic: mic)
        phone.final = "  "
        model.start()
        try await wait { mic.active }
        mic.feed?(Data(repeating: 0, count: WatchWire.minBytes), 0)
        model.stop()
        try await wait { model.phase == .failed }
        #expect(model.issue == .empty)
        #expect(await phone.repository.requests.isEmpty)
    }

    @Test func gapsOddOrOversizePacketsInvalidateTheDraft() async throws {
        for (start, size) in [(0, 0), (0, 1), (12, 4), (0, WatchWire.packetBytes + 2)] {
            let phone = Phone(), id = UUID()
            _ = try await phone.send(.init(id: id, command: .begin))
            let malformed = WatchCommand.audio(offset: start, bytes: Data(repeating: 0, count: size))
            let result = try await phone.send(.init(id: id, command: malformed))
            #expect(result == .failure(.recording))
            #expect(phone.dictation?.completed == true)
            #expect(await phone.repository.requests.isEmpty)
        }
        let data = Data(repeating: 0, count: WatchWire.maxMessage + 1)
        #expect(throws: WatchIssue.connection) { try WatchWire.decode(WatchRequest.self, from: data) }
    }
}
#endif
