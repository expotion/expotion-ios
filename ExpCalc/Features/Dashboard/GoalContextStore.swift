import Foundation

/// Local calculator inputs belong to one diary, including when that diary is a guest.
@MainActor
struct GoalContextStore {
    private struct Inputs: Codable {
        let female: Bool
        let height: String
        let age: String
        let weight: String
        let known: String
        let activity: Double
        let lastMeasurement: Weight?
    }

    private let api: APIClient
    private let file: URL?

    init(api: APIClient) {
        self.api = api
        guard let id = api.userID, !id.isEmpty else {
            file = nil
            return
        }
        let account = AccountStorage(userID: id, environment: api.cacheEnvironment)
        file = account.file("goal-context", in: URL.applicationSupportDirectory.appending(path: "GoalContexts"))
    }

    func load() -> (params: GoalEstimate, lastMeasurement: Weight?)? {
        guard let file, let data = try? Data(contentsOf: file),
              let saved = try? JSONDecoder().decode(Inputs.self, from: data),
              let activity = GoalEstimate.Activity(rawValue: saved.activity) else { return nil }
        let params = GoalEstimate(female: saved.female, height: saved.height, age: saved.age,
                            weight: saved.weight, known: saved.known, activity: activity)
        return (params, saved.lastMeasurement)
    }

    func save(_ params: GoalEstimate, lastMeasurement: Weight?) {
        guard let file else { return }
        let inputs = Inputs(female: params.female, height: params.height, age: params.age,
                            weight: params.weight, known: params.known, activity: params.activity.rawValue, lastMeasurement: lastMeasurement)
        do {
            var directory = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var options = URLResourceValues()
            options.isExcludedFromBackup = true
            try directory.setResourceValues(options)
            try JSONEncoder().encode(inputs).write(to: file, options: [.atomic, .completeFileProtection])
        } catch {
            // A local cache failure must not invalidate an already saved goal.
        }
    }

    func latestMeasurement() async -> Weight? {
        guard file != nil, !Task.isCancelled,
              let rows = try? await api.weightRepository.weights(timed: true),
              !Task.isCancelled else { return nil }
        let today = DiaryDay.key(.now)
        // OfflineMetrics orders daily and timed readings by local date, then time.
        return rows.last {
            $0.date <= today && (30...300).contains($0.kg) && DiaryDay.date($0.date) != nil
        }
    }
}
