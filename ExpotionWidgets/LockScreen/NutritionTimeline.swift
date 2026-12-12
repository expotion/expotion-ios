import SwiftUI
import WidgetKit

struct NutritionEntry: TimelineEntry {
    let date: Date
    let nutrition: NutritionSnapshot
}

struct NutritionTimeline: TimelineProvider {
    func placeholder(in context: Context) -> NutritionEntry {
        NutritionEntry(date: .now, nutrition: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (NutritionEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry(at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NutritionEntry>) -> Void) {
        let now = Date.now
        let nextDay = WidgetSchedule.nextDay(after: now)
        completion(Timeline(entries: [entry(at: now), entry(at: nextDay)], policy: .after(nextDay)))
    }

    private func entry(at time: Date) -> NutritionEntry {
        let cached = NutritionSurfaceStore.load()
        if var cached, Calendar.current.isDate(cached.day, inSameDayAs: time) {
            if let home = HomeData.load(), home.expert, Calendar.current.isDate(home.day, inSameDayAs: time),
               let inbox = RoutineInbox.shared {
                cached.upcomingRoutines = inbox.overlay(home).upcomingRoutineTitles
            }
            return NutritionEntry(date: time, nutrition: cached)
        }
        return NutritionEntry(date: time, nutrition: .empty(on: time))
    }
}
