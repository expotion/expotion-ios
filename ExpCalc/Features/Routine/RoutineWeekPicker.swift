import ExpotionDesign
import SwiftUI

struct RoutineWeekPicker: View {
    let model: RoutineModel
    private let locale = Locale.current
    private let weekdays = [L("Пн"), L("Вт"), L("Ср"), L("Чт"), L("Пт"), L("Сб"), L("Вс")]

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                ExpIconButton(title: L("Предыдущая неделя"), icon: "chevron.left", size: 36) { model.moveWeek(-1) }
                Spacer(minLength: 0)
                Button { model.selectedDay = .now } label: {
                    Text(weekTitle)
                        .expFont(.subheadline, weight: .semibold)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .buttonStyle(.plain)
                .accessibilityHint(L("Вернуться к сегодняшнему дню"))
                Spacer(minLength: 0)
                ExpIconButton(title: L("Следующая неделя"), icon: "chevron.right", size: 36) { model.moveWeek(1) }
            }
            HStack(spacing: 2) {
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
                Circle()
                    .fill(items.isEmpty ? Color.clear : count == items.count ? ExpCalcStyle.green : Color.secondary.opacity(0.4))
                    .frame(width: 4, height: 4)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(isSelected ? ExpCalcStyle.green : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(isSelected ? ExpCalcStyle.green.opacity(0.10) : .clear, in: .rect(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).day().month().locale(locale)))
        .accessibilityValue(items.isEmpty ? L("Нет целей") : L("Выполнено %lld из %lld", count, items.count))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("routine.day.\(key)")
    }
}
