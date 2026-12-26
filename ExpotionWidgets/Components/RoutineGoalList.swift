import SwiftUI

struct RoutineGoalList: View {
    let titles: [String]
    let compact: Bool

    var body: some View {
        let visibleTitles = Array(titles.prefix(compact ? 3 : HomeData.activityTaskLimit))
        let rows = max(1, visibleTitles.count)
        VStack(alignment: .leading, spacing: compact ? 2 : 4) {
            if visibleTitles.isEmpty {
                Text(L("Нет незакрытых целей"))
                    .foregroundStyle(.secondary)
                    .lineLimit(compact ? 2 : 4)
            } else {
                ForEach(visibleTitles.indices, id: \.self) { index in
                    HStack(alignment: .firstTextBaseline, spacing: compact ? 3 : 6) {
                        Image(systemName: "circle")
                            .font(.system(size: compact ? 6 : 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(visibleTitles[index])
                            .lineLimit((compact ? 3 : HomeData.activityTaskLimit) / rows)
                    }
                }
            }
        }
        .widgetFont(compact ? 10 : 14, upTo: compact ? 14 : 22, weight: .medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Цели рутины"))
        .accessibilityValue(visibleTitles.isEmpty ? L("Нет незакрытых целей") : visibleTitles.joined(separator: ", "))
    }
}
