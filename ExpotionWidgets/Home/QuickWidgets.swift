import SwiftUI
import WidgetKit

// Keep the configurable day widget and its installed instances. Give the other
// two small layouts their own gallery entries with fixed snapshots and routes.
enum QuickContent: String {
    case calories, weight

    func entry(at date: Date, preview: Bool) -> HomeEntry {
        let config = DiaryConfiguration()
        config.smallContent = self == .calories ? .calories : .weight
        return HomeEntry.make(date, config: config, family: .systemSmall, tall: false, preview: preview)
    }
}

private struct QuickHomeProvider: TimelineProvider {
    let content: QuickContent

    func placeholder(in context: Context) -> HomeEntry {
        content.entry(at: .now, preview: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (HomeEntry) -> Void) {
        completion(content.entry(at: .now, preview: context.isPreview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HomeEntry>) -> Void) {
        let now = Date.now
        let next = WidgetSchedule.nextDay(after: now)
        completion(Timeline(entries: WidgetSchedule.includingExpiry([now, next]).map { content.entry(at: $0, preview: false) }, policy: .after(next)))
    }
}

struct HomeCaloriesWidget: Widget {
    var body: some WidgetConfiguration { QuickContent.calories.configuration }
}

struct HomeWeightWidget: Widget {
    var body: some WidgetConfiguration { QuickContent.weight.configuration }
}

private extension QuickContent {
    @MainActor var configuration: some WidgetConfiguration {
        let content = self
        return StaticConfiguration(kind: "expotion.home." + content.rawValue, provider: QuickHomeProvider(content: content)) { entry in
            HomeDiaryView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(entry.widgetsEnabled ? entry.destination.url : nil)
        }
        .configurationDisplayName(content == .calories ? L("Калории") : L("Вес"))
        .description(content == .calories
            ? L("Кольцо дневной цели и оставшиеся калории. Коснись, чтобы добавить еду.")
            : L("Последний замер за неделю. Коснись, чтобы записать вес."))
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}
