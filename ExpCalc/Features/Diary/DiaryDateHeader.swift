import ExpotionDesign
import SwiftUI

struct DiaryDateHeader: View {
    let day: Date
    @Binding var showCalendar: Bool
    let move: (Int) -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .caption) private var dateTextHeight: CGFloat = 22
    private var dateControlHeight: CGFloat { max(ExpCalcStyle.dayControlSize, dateTextHeight) }
    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    var body: some View {
        let dateLayout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 6))
        dateLayout {
            VStack(alignment: .leading, spacing: 3) {
                if !isToday {
                    Text(day.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "ru_RU"))))
                        .expFont(.caption, weight: .semibold).foregroundStyle(.secondary)
                }
                ViewThatFits(in: .horizontal) {
                    Text(day, format: .dateTime.day().month(.wide).locale(Locale(identifier: "ru_RU")))
                        .fixedSize(horizontal: true, vertical: false)
                    Text(day, format: .dateTime.day().month(.abbreviated).locale(Locale(identifier: "ru_RU")))
                }
                .expFont(.title3, weight: .semibold)
                .accessibilityIdentifier("diary.day")
            }
            if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
            HStack(spacing: 6) {
                ExpIconButton(title: "Предыдущий день", icon: "chevron.left", size: ExpCalcStyle.dayControlSize) { move(-1) }
                Button { showCalendar = true } label: {
                    ViewThatFits(in: .horizontal) {
                        Label(isToday ? "Сегодня" : "Дата", fixedSymbol: "calendar", size: 14)
                            .fixedSize(horizontal: true, vertical: false)
                        ExpSymbol("calendar", size: 14)
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: dateControlHeight)
                }
                .expFont(.caption, weight: .medium)
                .foregroundStyle(.primary)
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityLabel(isToday ? "Сегодня" : "Дата")
                .accessibilityIdentifier("diary.calendar")
                ExpIconButton(title: "Следующий день", icon: "chevron.right", size: ExpCalcStyle.dayControlSize) { move(1) }
                    .disabled(isToday).opacity(isToday ? 0.45 : 1)
            }
        }
    }
}
