import SwiftUI
import WidgetKit

struct HomeDiaryView: View {
    let entry: HomeEntry
    @Environment(\.dynamicTypeSize) private var size
    private var large: Bool { size >= .xxLarge }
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
            let gap = (large ? 3 : (tall ? 11 : 7)) * scale
            VStack(spacing: gap) {
                if tall {
                    HStack {
                        Text(L("Сегодня")).widgetFont(19, upTo: 23, weight: .bold)
                        Spacer()
                        if nutrition.calorieGoal > 0 {
                            Text(entry.calorieBalance)
                                .foregroundStyle(.secondary)
                        }
                    }.frame(height: large ? 30 : 22 * scale)
                }
                WidgetStats(nutrition: nutrition, tall: tall, scale: scale)
                    .frame(height: max(large ? 82 : 0, (tall ? 96 : 82) * scale))
                selector.frame(height: large ? 40 : 32 * scale)
                center(scale)
                if tall || entry.footer == .week {
                    HomeWeekChart(date: entry.date, week: data.week).frame(height: (tall ? 76 : 61) * scale)
                }
                if entry.footer != .week {
                    HomeFooterView(entry: entry).frame(height: large ? 44 : (tall ? 45 : 40) * scale)
                }
            }
            .padding((large ? 10 : 16) * scale)
            .widgetFont(13, upTo: 18, weight: .medium)
            .monospacedDigit().lineLimit(1)
            .buttonStyle(.plain)
        }
    }

    private var selector: some View {
        HStack(spacing: 0) {
            ForEach(entry.tabs, id: \.self) { tab in
                Button(intent: ChooseHomePage(tab, key: entry.key)) {
                    ViewThatFits(in: .horizontal) {
                        Text(tab.label).fixedSize()
                        Image(systemName: tab == .meals ? "fork.knife" : (tab == .weight ? "scalemass" : "checklist"))
                    }
                        .widgetFont(13, upTo: 18, weight: entry.page == tab ? .semibold : .medium)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if entry.page == tab {
                                Capsule().fill(Color(uiColor: .secondarySystemGroupedBackground))
                                    .shadow(color: .black.opacity(0.1), radius: 2, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(tab.label)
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
                selector.frame(height: large ? 44 : 34)
                center(1)
            }
        }.padding(18).widgetFont(14, upTo: 19, weight: .medium)
            .buttonStyle(.plain).lineLimit(1)
    }
}
