import Foundation

let weightLocale = Locale.current

enum WeightRange: CaseIterable, Identifiable {
    case day, week, month, sixMonths, year

    var id: Self { self }
    var title: String {
        switch self {
        case .day: L("Д")
        case .week: L("Н")
        case .month: L("М")
        case .sixMonths: L("6М")
        case .year: L("Г")
        }
    }

    var accessibleTitle: String {
        switch self {
        case .day: L("День")
        case .week: L("Неделя")
        case .month: L("Месяц")
        case .sixMonths: L("Шесть месяцев")
        case .year: L("Год")
        }
    }

    var bucket: Calendar.Component {
        switch self {
        case .day, .week, .month: .day
        case .sixMonths: .weekOfYear
        case .year: .month
        }
    }

    func period(endingOn date: Date, calendar: Calendar) -> DateInterval {
        let today = calendar.startOfDay(for: date)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? date
        let start: Date?
        switch self {
        case .day: start = today
        case .week: start = calendar.date(byAdding: .day, value: -7, to: tomorrow)
        case .month: start = calendar.date(byAdding: .month, value: -1, to: tomorrow)
        case .sixMonths: start = calendar.date(byAdding: .month, value: -6, to: tomorrow)
        case .year: start = calendar.date(byAdding: .year, value: -1, to: tomorrow)
        }
        return DateInterval(start: start ?? today, end: tomorrow)
    }

    func dateLabel(for period: DateInterval) -> String {
        let format = Date.FormatStyle.dateTime.day().month(.abbreviated).year().locale(weightLocale)
        if self == .day { return period.start.formatted(format) }
        let inclusiveEnd = period.end.addingTimeInterval(-1)
        return "\(period.start.formatted(format)) – \(inclusiveEnd.formatted(format))"
    }

    func axisLabel(for date: Date) -> String {
        let format: Date.FormatStyle
        switch self {
        case .day: format = .dateTime.hour().minute()
        case .month: format = .dateTime.day().month(.abbreviated)
        case .week: format = .dateTime.weekday(.short)
        case .sixMonths, .year: format = .dateTime.month(.abbreviated)
        }
        return date.formatted(format.locale(weightLocale))
    }

    func ticks(in period: DateInterval, calendar: Calendar) -> [Date] {
        let component: Calendar.Component
        let stride: Int
        switch self {
        case .day: (component, stride) = (.hour, 6)
        case .week: (component, stride) = (.day, 1)
        case .month: (component, stride) = (.day, 7)
        case .sixMonths: (component, stride) = (.month, 1)
        case .year: (component, stride) = (.month, 3)
        }
        let anchor = component == .month
            ? calendar.dateInterval(of: .month, for: period.start)?.start ?? period.start
            : period.start
        var result: [Date] = []
        var tick = anchor
        while tick < period.end {
            if tick >= period.start { result.append(tick) }
            guard let next = calendar.date(byAdding: component, value: stride, to: tick), next > tick else { break }
            tick = next
        }
        return result
    }
}
