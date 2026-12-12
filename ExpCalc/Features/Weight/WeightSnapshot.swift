import Foundation

struct WeightPoint: Identifiable {
    let date: Date
    let kg: Double
    let period: DateInterval
    var id: Date { date }
}

struct WeightSnapshot {
    let period: DateInterval
    let points: [WeightPoint]
    let average: Double?
    let ticks: [Date]

    var verticalDomain: ClosedRange<Double> {
        let margin = 0.5
        let minimum = floor((points.map(\.kg).min() ?? 0) - margin)
        let maximum = ceil((points.map(\.kg).max() ?? 1) + margin)
        return minimum...maximum
    }

    var hourlyChange: Double? {
        guard let first = points.first, let last = points.last, last.date > first.date else { return nil }
        return (last.kg - first.kg) * 3600 / last.date.timeIntervalSince(first.date)
    }

    init(weights: [Weight], range: WeightRange, date: Date = .now) {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        let period = range.period(endingOn: date, calendar: calendar)
        self.period = period
        ticks = range.ticks(in: period, calendar: calendar)
        if range == .day {
            let key = DiaryDay.key(date)
            // A date-only entry has no known time. Never plot it as a midday measurement.
            let measurements = weights.compactMap { weight -> WeightPoint? in
                guard weight.date == key, weight.kg.isFinite, let time = weight.time else { return nil }
                let parts = time.split(separator: ":")
                guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
                      (0...23).contains(hour), (0...59).contains(minute),
                      let instant = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: period.start),
                      instant < period.end else { return nil }
                return WeightPoint(date: instant, kg: weight.kg, period: period)
            }.sorted { $0.date < $1.date }
            points = measurements
            average = measurements.isEmpty ? nil : measurements.reduce(0) { $0 + $1.kg } / Double(measurements.count)
            return
        }
        var buckets: [DateInterval: [Double]] = [:]
        var sum = 0.0
        var count = 0
        for weight in weights {
            guard weight.kg.isFinite, let date = DiaryDay.date(weight.date), date >= period.start, date < period.end,
                  let bucket = calendar.dateInterval(of: range.bucket, for: date) else { continue }
            buckets[bucket, default: []].append(weight.kg)
            sum += weight.kg
            count += 1
        }
        average = count == 0 ? nil : sum / Double(count)
        points = buckets.map { bucket, values in
            let start = max(bucket.start, period.start)
            let end = min(bucket.end, period.end)
            let center = start.addingTimeInterval(end.timeIntervalSince(start) / 2)
            return WeightPoint(date: center, kg: values.reduce(0, +) / Double(values.count),
                               period: DateInterval(start: start, end: end))
        }.sorted { $0.date < $1.date }
    }
}
