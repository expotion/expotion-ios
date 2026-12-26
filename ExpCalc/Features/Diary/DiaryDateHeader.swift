import ExpotionDesign
import SwiftUI

struct DiaryDateHeader: View {
    let day: Date
    @Binding var showCalendar: Bool
    let move: (Int) -> Void
    @Environment(\.expUsesLargeLayout) private var large
    private var buttonDiameter: CGFloat { large ? ExpCalcStyle.minimumTapSize : ExpCalcStyle.dayControlSize }
    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    private var calendarLabel: some View {
        HStack(spacing: 6) {
            ExpSymbol("calendar", size: 14)
            Text(isToday ? L("Сегодня") : L("Дата")).fixedSize()
        }
        .fixedSize()
    }

    var body: some View {
        let dateLayout = large
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 6))
        dateLayout {
            VStack(alignment: .leading, spacing: 3) {
                if !isToday {
                    Text(day.formatted(.dateTime.weekday(.wide).locale(Locale.current)))
                        .expFont(.caption, weight: .semibold).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ViewThatFits(in: .horizontal) {
                    Text(day, format: .dateTime.day().month(.wide).locale(Locale.current))
                        .fixedSize(horizontal: true, vertical: false)
                    Text(day, format: .dateTime.day().month(.abbreviated).locale(Locale.current))
                }
                .expFont(.title3, weight: .semibold)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(day.formatted(date: .long, time: .omitted))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("diary.day")
            }
            if !large { Spacer(minLength: 0) }
            HStack(spacing: 6) {
                ExpIconButton(title: L("Предыдущий день"), icon: "chevron.left", size: buttonDiameter) { move(-1) }
                Button { showCalendar = true } label: {
                    Group {
                        if large {
                            calendarLabel
                        } else {
                            ViewThatFits(in: .horizontal) {
                                calendarLabel
                                ExpSymbol("calendar", size: 14)
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(minWidth: ExpCalcStyle.minimumTapSize, minHeight: buttonDiameter)
                    .contentShape(.capsule)
                }
                .expFont(.caption, weight: .medium)
                .foregroundStyle(.primary)
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityLabel(isToday ? L("Сегодня") : L("Дата"))
                .accessibilityValue(day.formatted(date: .long, time: .omitted))
                .accessibilityIdentifier("diary.calendar")
                ExpIconButton(title: L("Следующий день"), icon: "chevron.right", size: buttonDiameter) { move(1) }
                    .disabled(isToday).opacity(isToday ? 0.45 : 1)
            }
        }
    }
}
