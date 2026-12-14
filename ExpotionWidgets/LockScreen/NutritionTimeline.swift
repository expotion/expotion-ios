import SwiftUI
import WidgetKit

struct NutritionEntry: TimelineEntry {
    let date: Date
    let nutrition: NutritionSnapshot
    var widgetsEnabled = true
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
        completion(Timeline(entries: WidgetSchedule.includingExpiry([now, nextDay]).map { entry(at: $0) }, policy: .after(nextDay)))
    }

    private func entry(at time: Date) -> NutritionEntry {
        let cached = NutritionSurfaceStore.load()
        let home = HomeData.load()?.rolled(to: time)
        var snapshot = cached.flatMap { Calendar.current.isDate($0.day, inSameDayAs: time) ? $0 : nil } ?? .empty(on: time)
        snapshot.features = home?.features ?? cached?.features?.at(time)
        if !NutritionSurfaceStore.widgetsEnabled || snapshot.features?.fullAccess == false {
            return NutritionEntry(date: time, nutrition: .empty(on: time), widgetsEnabled: false)
        }
        if let home, home.allowsRoutine, let inbox = RoutineInbox.shared {
            snapshot.upcomingRoutines = inbox.overlay(home).upcomingRoutineTitles
        }
        return NutritionEntry(date: time, nutrition: snapshot)
    }
}
