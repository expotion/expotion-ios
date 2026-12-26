import SwiftUI
import WidgetKit

struct HomeDiaryView: View {
    let entry: HomeEntry
    private var data: HomeData { entry.data }
    private var tall: Bool { entry.tall }
    private var nutrition: NutritionSnapshot { entry.nutrition }
    var body: some View {
        if entry.widgetsEnabled {
            switch entry.family {
            case .systemSmall: HomeSmallView(entry: entry)
            case .systemMedium: HomeMediumView(entry: entry)
            case .systemExtraLarge: wide
            default: diary
            }
        } else {
            DisabledWidgetView()
        }
    }

    private var diary: some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / 350, geo.size.height / (tall ? 535 : 350))
            let gap = (tall ? 11 : 7) * scale
            VStack(spacing: gap) {
                if tall {
                    HStack {
                        Text(L("Сегодня")).font(.system(size: 19, weight: .bold))
                        Spacer()
                        if nutrition.calorieGoal > 0 {
                            Text(entry.calorieBalance)
                                .foregroundStyle(.secondary)
                        }
                    }.frame(height: 22 * scale)
                }
                WidgetStats(nutrition: nutrition, tall: tall, scale: scale).frame(height: (tall ? 96 : 82) * scale)
                selector.frame(height: 32 * scale)
                center(scale)
                if tall || entry.footer == .week {
                    HomeWeekChart(date: entry.date, week: data.week).frame(height: (tall ? 76 : 61) * scale)
                }
                if entry.footer != .week {
                    HomeFooterView(entry: entry).frame(height: (tall ? 45 : 40) * scale)
                }
            }
            .padding(16 * scale)
            .font(.system(size: 13, weight: .medium))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
            .buttonStyle(.plain)
        }
    }

    private var selector: some View {
        HStack(spacing: 0) {
            ForEach(entry.tabs, id: \.self) { tab in
                Button(intent: ChooseHomePage(tab, key: entry.key)) {
                    Text(tab.label)
                        .font(.system(size: 13, weight: entry.page == tab ? .semibold : .medium))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if entry.page == tab {
                                Capsule().fill(Color(uiColor: .secondarySystemGroupedBackground))
                                    .shadow(color: .black.opacity(0.1), radius: 2, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .accessibilityAddTraits(entry.page == tab ? .isSelected : [])
            }
        }
        .padding(2).background(.primary.opacity(0.08), in: Capsule())
    }

    private func center(_ scale: CGFloat) -> some View {
        GeometryReader { middle in
            switch entry.page {
            case .weight: HomeWeightPanel(entry: entry)
            case .routine: HomeRoutinePanel(data: data, tall: tall, height: middle.size.height, scale: scale)
            default: HomeMealRows(meals: data.meals, tall: tall)
            }
        }
    }

    private var wide: some View {
        HStack(spacing: 20) {
            VStack(spacing: 12) {
                WidgetStats(nutrition: nutrition, tall: tall, scale: 1).frame(height: 85)
                HomeWeekChart(date: entry.date, week: data.week)
                if entry.footer != .week { HomeFooterView(entry: entry).frame(height: 42) }
            }
            Divider()
            VStack(spacing: 12) {
                selector.frame(height: 34)
                center(1)
            }
        }.padding(18).font(.system(size: 14, weight: .medium))
            .buttonStyle(.plain).lineLimit(1).minimumScaleFactor(0.75)
    }
}
