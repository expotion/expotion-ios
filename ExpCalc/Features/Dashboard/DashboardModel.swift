import Foundation
import Observation

protocol DashboardEntryReading: Sendable {
    func entries(date: String) async throws -> [Entry]
}

extension DiaryRepository: DashboardEntryReading {}

@MainActor @Observable
final class DashboardModel {
    private var measurements: [Weight] = []
    private var todayEntries: [Entry]?
    private(set) var loaded = false
    var issue: String?
    @ObservationIgnored private var currentLoad: UUID?

    func calories(excluding hidden: (String) -> Bool) -> Double? {
        todayEntries?.filter { !hidden($0.id) }
            .reduce(0) { $0 + ($1.product.diaryNutrient(\.caloriesPer100g, grams: $1.grams) ?? 0) }
    }

    func history(expert: Bool, excluding hidden: (String) -> Bool) -> WeightHistory {
        WeightHistory(sortedMeasurements: measurements.filter { !hidden($0.id) }, expert: expert)
    }

    private func replaceMeasurements(_ values: [Weight]) {
        measurements = values.filter { $0.kg.isFinite }.sorted {
            ($0.date, $0.time ?? "") < ($1.date, $1.time ?? "")
        }
    }

    func apply(_ saved: Weight) {
        // An older request completing after a successful edit must not overwrite it.
        currentLoad = nil
        let others = measurements.filter {
            $0.id != saved.id && ($0.date != saved.date || $0.time != saved.time)
        }
        replaceMeasurements(others + [saved])
        loaded = true
    }

    func load(weights: any WeightReading, diary: any DashboardEntryReading, date: Date = .now) async {
        let request = UUID()
        currentLoad = request
        async let daily = diary.entries(date: DiaryDay.key(date))
        do {
            let result = try await weights.weights(timed: true)
            guard !Task.isCancelled, currentLoad == request else { return }
            replaceMeasurements(result)
            issue = nil
        } catch {
            guard !Task.isCancelled, currentLoad == request else { return }
            issue = ConnectionRegion.inlineMessage(for: error)
        }
        let entries = try? await daily
        guard !Task.isCancelled, currentLoad == request else { return }
        if let entries { todayEntries = entries }
        loaded = true
    }
}
