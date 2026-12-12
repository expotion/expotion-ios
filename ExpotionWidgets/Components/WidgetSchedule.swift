import Foundation
import ExpotionDomain

enum WidgetSchedule {
    static func nextDay(after now: Date, calendar: Calendar = .current) -> Date {
        calendar.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(60 * 60)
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
