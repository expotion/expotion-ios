import Foundation
import ExpotionDomain

enum WidgetSchedule {
    static func nextDay(after now: Date, calendar: Calendar = .current) -> Date {
        calendar.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(60 * 60)
    }

    static func includingExpiry(_ dates: [Date]) -> [Date] {
        guard let expiry = (HomeData.load()?.features ?? NutritionSurfaceStore.load()?.features)?.expiresAt,
              let first = dates.first, let last = dates.last,
              expiry > first, expiry < last, !dates.contains(expiry) else { return dates }
        return (dates + [expiry]).sorted()
    }

    static func dates(from now: Date, through next: Date, followsMeal: Bool,
                      calendar: Calendar = .current) -> [Date] {
        guard followsMeal else { return [now, next] }
        let transitions = MealSchedule.transitions.compactMap { hour -> Date? in
            guard let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now),
                  date > now && date < next else { return nil }
            return date
        }
        return [now] + transitions + [next]
    }
}
