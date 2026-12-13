import Foundation

enum MetricChange: Codable, Sendable {
    case weight(Weight)
    case removeWeight(String)
    case goals(Goals, String)
    case create(String, RoutineDraft)
    case rename(String, String)
    case mark(String, String, Bool)
    case archive(String, String)

    func resolved(_ ids: [String: String]) -> MetricChange {
        switch self {
        case .removeWeight(let id): .removeWeight(ids[id] ?? id)
        case .rename(let id, let title): .rename(ids[id] ?? id, title)
        case .mark(let id, let date, let done): .mark(ids[id] ?? id, date, done)
        case .archive(let id, let date): .archive(ids[id] ?? id, date)
        default: self
        }
    }
}

struct PendingMetric: Codable {
    let change: MetricChange
    // A POST without an acknowledgement must be reconciled before another attempt.
    var existingIDs: Set<String>?
}

struct MetricSnapshot: Codable {
    var weights: [Weight] = []
    var days: [String: RoutineDay] = [:]
    var current: Goals?
    var daily: [String: Goals] = [:]
    var pending: [PendingMetric] = []
    var ids: [String: String] = [:]

    mutating func apply(_ change: MetricChange) {
        switch change.resolved(ids) {
        case .weight(let value):
            weights.removeAll { $0.date == value.date && $0.time == value.time }
            weights.append(value)
        case .removeWeight(let id):
            weights.removeAll { $0.id == id }
        case .goals(let value, let date):
            // Older pending writes can predate the custom-goals flag.
            var saved = value
            saved.hasCustomGoals = true
            current = saved
            daily[date] = saved
        case .create(let id, let draft):
            if days[draft.date] == nil { days[draft.date] = RoutineDay(date: draft.date, items: []) }
            for day in days.keys where day >= draft.date {
                guard draft.recurrence == .daily || day == draft.date else { continue }
                if draft.recurrence == .daily, let weekdays = draft.weekdays, let date = DiaryDay.date(day) {
                    let weekday = Calendar(identifier: .gregorian).component(.weekday, from: date)
                    guard weekdays.contains((weekday + 5) % 7 + 1) else { continue }
                }
                guard days[day]?.items.contains(where: { $0.id == id }) == false else { continue }
                days[day]?.items.append(RoutineItem(id: id, title: draft.title, completed: false))
            }
        case .archive(let id, let date):
            for day in days.keys where day >= date { days[day]?.items.removeAll { $0.id == id } }
        case .rename(let id, let title):
            for day in days.keys {
                if let i = days[day]?.items.firstIndex(where: { $0.id == id }) { days[day]?.items[i].title = title }
            }
        case .mark(let id, let date, let completed):
            if let i = days[date]?.items.firstIndex(where: { $0.id == id }) {
                days[date]?.items[i].completed = completed
            }
        }
    }

    mutating func overlay() {
        for item in pending { apply(item.change) }
    }

    mutating func confirm(_ input: MetricChange, _ result: MetricChange) {
        switch (input, result) {
        case (.weight(let local), .weight(let saved)) where local.id.hasPrefix("offline-"):
            ids[local.id] = saved.id
        case (.create(let local, _), .create(let saved, _)):
            ids[local] = saved
            for day in days.keys {
                guard var row = days[day], let item = row.items.first(where: { $0.id == local }) else { continue }
                row.items.removeAll { $0.id == local || $0.id == saved }
                row.items.append(RoutineItem(id: saved, title: item.title, completed: item.completed))
                days[day] = row
            }
        default: break
        }
        apply(result)
        overlay()
    }
}
