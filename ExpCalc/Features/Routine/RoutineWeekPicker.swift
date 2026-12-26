import ExpotionDesign
import SwiftUI

struct RoutineWeekPicker: View {
    let model: RoutineModel
    private let locale = Locale.current
    private let weekdays = [L("Пн"), L("Вт"), L("Ср"), L("Чт"), L("Пт"), L("Сб"), L("Вс")]

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                ExpIconButton(title: L("Предыдущая неделя"), icon: "chevron.left") { model.moveWeek(-1) }
                Spacer(minLength: 0)
                Button { model.selectedDay = .now } label: {
                    Text(weekTitle)
                        .expFont(.subheadline, weight: .semibold)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: ExpCalcStyle.minimumTapSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(L("Вернуться к сегодняшнему дню"))
                Spacer(minLength: 0)
                ExpIconButton(title: L("Следующая неделя"), icon: "chevron.right") { model.moveWeek(1) }
            }
            RoutineDayGrid(spacing: 2) {
                ForEach(Array(model.week.enumerated()), id: \.element) { index, date in
                    dayButton(date, title: weekdays[index])
                }
            }
        }
        .disabled(!model.canNavigate)
        .expCard(padding: 10, horizontalPadding: 10, radius: ExpCalcStyle.mediumCardRadius)
    }

    private var weekTitle: String {
        guard let first = model.week.first, let last = model.week.last else { return "" }
        let format = DateIntervalFormatter()
        format.locale = locale
        format.timeZone = model.calendar.timeZone
        format.dateTemplate = "d MMM"
        return format.string(from: first, to: last)
    }

    private func dayButton(_ date: Date, title: String) -> some View {
        let key = DiaryDay.key(date)
        let isSelected = key == model.selectedKey
        let items = model.days[key]?.items ?? []
        let count = items.filter { model.checked($0, on: key) }.count
        return Button { model.selectedDay = date } label: {
            VStack(spacing: 3) {
                Text(title).expFont(.caption2, weight: .medium)
                Text(date.formatted(.dateTime.day())).expFont(.subheadline, weight: .semibold)
                Group {
                    if !items.isEmpty && count == items.count {
                        ExpSymbol("checkmark", size: 12, weight: .bold).foregroundStyle(ExpCalcStyle.green)
                    } else {
                        Circle().fill(items.isEmpty ? Color.clear : Color.secondary).frame(width: 6, height: 6)
                    }
                }
                    .frame(height: 12)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(.primary)
            .routineDaySelection(isSelected, background: .clear)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).day().month().locale(locale)))
        .accessibilityValue(items.isEmpty ? L("Нет целей") : L("Выполнено %lld из %lld", count, items.count))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("routine.day.\(key)")
    }
}
