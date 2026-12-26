import SwiftUI
import WidgetKit

struct HomeDiaryWidget: Widget {
    nonisolated static let kind = "expotion.home.day"
    private var families: [WidgetFamily] {
        var sizes: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge]
        if #available(iOS 27, *) { sizes.append(.systemExtraLargePortrait) }
        return sizes
    }

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: DiaryConfiguration.self, provider: HomeProvider()) { entry in
            HomeDiaryView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(entry.widgetsEnabled ? entry.destination.url : nil)
        }
        .configurationDisplayName(L("Мой день"))
        .description(L("КБЖУ, приёмы пищи, вес и рутина. Выбери раздел и нижний блок в настройках виджета."))
        .supportedFamilies(families)
        .contentMarginsDisabled()
    }
}
