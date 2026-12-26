import ExpotionDesign
import UIKit
import SwiftUI

struct NativeWeightCalendar: UIViewRepresentable {
    @Binding var day: Date
    let latest: [String: Double]

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = weightLocale
        calendar.timeZone = .autoupdatingCurrent
        calendar.firstWeekday = 2
        return calendar
    }

    private static func components(_ date: Date) -> DateComponents {
        calendar.dateComponents([.year, .month, .day], from: date)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UICalendarView {
        let view = UICalendarView()
        view.calendar = Self.calendar
        view.locale = weightLocale
        view.tintColor = UIColor(ExpCalcStyle.green)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.availableDateRange = DateInterval(start: .distantPast, end: .now)
        view.delegate = context.coordinator
        let selection = UICalendarSelectionSingleDate(delegate: context.coordinator)
        view.selectionBehavior = selection
        let selected = Self.components(min(day, .now))
        view.visibleDateComponents = selected
        selection.selectedDate = selected
        return view
    }

    func updateUIView(_ view: UICalendarView, context: Context) {
        let old = context.coordinator.parent
        context.coordinator.parent = self
        let selection = view.selectionBehavior as? UICalendarSelectionSingleDate
        let currentDate = selection?.selectedDate.flatMap { Self.calendar.date(from: $0) }
        if currentDate.map({ !Self.calendar.isDate($0, inSameDayAs: day) }) != false {
            let selected = Self.components(min(day, .now))
            view.setVisibleDateComponents(selected, animated: false)
            selection?.setSelected(selected, animated: false)
        }
        if old.latest != latest {
            let changed = Set(old.latest.keys).union(latest.keys).filter { old.latest[$0] != latest[$0] }
            view.reloadDecorations(forDateComponents: changed.compactMap(DiaryDay.date).map(Self.components), animated: true)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UICalendarView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        return uiView.systemLayoutSizeFitting(
            CGSize(width: width, height: 0),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
    }

    final class Coordinator: NSObject, UICalendarViewDelegate, UICalendarSelectionSingleDateDelegate {
        var parent: NativeWeightCalendar
        init(_ parent: NativeWeightCalendar) { self.parent = parent }

        func dateSelection(_ selection: UICalendarSelectionSingleDate, didSelectDate components: DateComponents?) {
            guard let components, let date = NativeWeightCalendar.calendar.date(from: components) else { return }
            parent.day = date
        }

        func calendarView(_ view: UICalendarView, decorationFor components: DateComponents) -> UICalendarView.Decoration? {
            guard let date = view.calendar.date(from: components),
                  let kg = parent.latest[DiaryDay.key(date)] else { return nil }
            let value = kg.formatted(.number.precision(.fractionLength(1)).locale(weightLocale))
            return .customView {
                let label = UILabel()
                label.text = value
                label.textColor = .secondaryLabel
                label.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
                label.textAlignment = .center
                label.adjustsFontSizeToFitWidth = true
                label.minimumScaleFactor = 0.75
                label.accessibilityLabel = L("%@ кг", value)
                return label
            }
        }
    }
}
