import SwiftUI
import WidgetKit

struct HomeProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> HomeEntry {
        entry(.now, DiaryConfiguration(), context, preview: true)
    }

    func snapshot(for configuration: DiaryConfiguration, in context: Context) async -> HomeEntry {
        entry(.now, configuration, context, preview: context.isPreview)
    }

    func timeline(for configuration: DiaryConfiguration, in context: Context) async -> Timeline<HomeEntry> {
        let now = Date.now
        let next = WidgetSchedule.nextDay(after: now)
        let followsMeal = context.family == .systemMedium
            || (context.family == .systemSmall && configuration.smallContent == .meal)
        let dates = WidgetSchedule.dates(from: now, through: next, followsMeal: followsMeal)
        return Timeline(entries: WidgetSchedule.includingExpiry(dates).map { entry($0, configuration, context) }, policy: .after(next))
    }

    private func entry(_ date: Date, _ config: DiaryConfiguration, _ context: Context, preview: Bool = false) -> HomeEntry {
        let tall: Bool
        if #available(iOS 27, *) { tall = context.family == .systemExtraLargePortrait } else { tall = false }
        return HomeEntry.make(date, config: config, family: context.family, tall: tall, preview: preview)
    }
}
