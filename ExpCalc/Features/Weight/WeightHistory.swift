import Foundation

/// The archive retains all measurements, including legacy rows without a timestamp.
struct WeightHistory {
    let days: [String: [Weight]]
    let visible: [Weight]
    private static let previewDayCount = 3

    init(sortedMeasurements: [Weight], expert: Bool) {
        days = Dictionary(grouping: sortedMeasurements, by: \.date)
        // The API prefers the untimed summary; otherwise the last measurement represents the day.
        visible = expert ? sortedMeasurements : days
            .compactMap { _, day in day.first(where: { $0.time == nil }) ?? day.last }
            .sorted { $0.date < $1.date }
    }

    var recentDays: [String] {
        Array(days.keys.sorted(by: >).prefix(Self.previewDayCount))
    }

    var latestByDate: [String: Double] {
        days.compactMapValues { $0.last?.kg }
    }

    var change: Double? { Self.change(in: visible) }

    static func change(in values: [Weight]) -> Double? {
        guard values.count > 1, let first = values.first, let last = values.last else { return nil }
        return last.kg - first.kg
    }

    static func average(in values: [Weight]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0) { $0 + $1.kg } / Double(values.count)
    }
}
