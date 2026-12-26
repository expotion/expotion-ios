import SwiftUI
import WidgetKit

struct NutritionCard: View {
    let nutrition: NutritionSnapshot
    let compact: Bool

    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let large = size >= .xxLarge
        HStack(spacing: compact ? (large ? 3 : 6) : (large ? 8 : 14)) {
            CalorieRing(nutrition: nutrition, compact: compact)
                .frame(width: compact ? 46 : 86, height: compact ? 46 : 86)

            Group {
                if !compact, let routineTitles = nutrition.routineTitles {
                    Link(destination: NutritionShortcut.routine.url) {
                        RoutineGoalList(titles: routineTitles, compact: compact)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(L("Открывает рутину"))
                } else {
                    WidgetMacros(nutrition: nutrition, style: compact ? .lockScreen : .activity, spacing: compact ? (large ? 1 : 3) : 6)
                }
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: compact ? 4 : 7) {
                if nutrition.features?.barcode != false {
                    shortcut(.barcode, symbol: "barcode.viewfinder", title: L("Штрихкод"))
                }
                shortcut(.meal, symbol: "plus", title: L("Добавить приём"))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func shortcut(_ action: NutritionShortcut, symbol: String, title: String) -> some View {
        Link(destination: action.url) {
            Image(systemName: symbol)
                .font(.system(size: compact ? 11 : 17, weight: .semibold))
                .frame(width: compact ? 22 : (size >= .xxLarge ? 44 : 40), height: compact ? 22 : (size >= .xxLarge ? 44 : 40))
                .background(.primary.opacity(compact ? 0.12 : 0.08), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}
