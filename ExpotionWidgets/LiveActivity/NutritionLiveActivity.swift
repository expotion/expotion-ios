import ActivityKit
import SwiftUI
import WidgetKit

struct NutritionLiveActivity: Widget {
    private func current(_ snapshot: NutritionSnapshot) -> NutritionSnapshot {
        var current = Calendar.current.isDateInToday(snapshot.day) ? snapshot : .empty
        current.features = snapshot.features?.at(.now)
        return current
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NutritionActivityAttributes.self) { context in
            NutritionLiveActivityCard(nutrition: current(context.state))
                .activitySystemActionForegroundColor(.primary)
                .widgetURL(NutritionShortcut.diary.url)
        } dynamicIsland: { _ in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) { EmptyView() }
            } compactLeading: {
                EmptyView()
            } compactTrailing: {
                EmptyView()
            } minimal: {
                EmptyView()
            }
        }
    }
}

private struct NutritionLiveActivityCard: View {
    let nutrition: NutritionSnapshot

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @Environment(\.isActivityFullscreen) private var isFullscreen
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var size

    private var showsGlass: Bool {
        !isLuminanceReduced && !isFullscreen && !reduceTransparency && contrast != .increased
    }
    private var glassTint: Color {
        colorScheme == .dark ? .white.opacity(0.24) : .black.opacity(0.30)
    }

    var body: some View {
        NutritionCard(nutrition: nutrition, compact: false)
            .padding(.horizontal, size >= .xxLarge ? 12 : 18)
            .padding(.vertical, 12)
            .background {
                if showsGlass {
                    Color.clear
                        .glassEffect(.regular.tint(glassTint), in: .rect(cornerRadius: 24))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .activityBackgroundTint(Color(uiColor: .secondarySystemBackground).opacity(showsGlass ? 0.20 : 1))
    }
}
