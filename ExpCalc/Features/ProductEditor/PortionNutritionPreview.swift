import ExpotionDesign
import SwiftUI

struct PortionNutritionPreview: View {
    let additions: [(product: Product, grams: Double)]
    let visibleEntries: [Entry]
    let pendingItems: [MealBasket.Item]
    let dayGoals: Goals?

    init(product: Product, visibleEntries: [Entry], pendingItems: [MealBasket.Item], dayGoals: Goals?, amount: Double) {
        self.init(additions: [(product, amount)], visibleEntries: visibleEntries, pendingItems: pendingItems, dayGoals: dayGoals)
    }

    init(additions: [(product: Product, grams: Double)], visibleEntries: [Entry],
         pendingItems: [MealBasket.Item], dayGoals: Goals?) {
        self.additions = additions
        self.visibleEntries = visibleEntries
        self.pendingItems = pendingItems
        self.dayGoals = dayGoals
    }

    var body: some View {
        let energy = preview(.energy)
        let rows = [energy, preview(.protein), preview(.fat), preview(.carbs)]
        return VStack(spacing: 0) {
            if let goals = dayGoals, goals.cal.isFinite, goals.cal > 0,
               let current = energy.current, let added = energy.added {
                let progress = NutritionProgress(value: current + added, goal: goals.cal, mode: goals.goalMode)
                HStack(spacing: 10) {
                    NutritionProgressBar(
                        progress: progress, color: ExpCalcStyle.greenGradient,
                        track: Color.primary.opacity(0.06), height: 6.8
                    )
                    Text(diaryPercent(progress.ratio))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                }
                .padding(.bottom, 8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("Дневная цель по калориям с этой порцией"))
                .accessibilityValue(diaryPercent(progress.ratio))
            }
            HStack(spacing: 6) {
                Color.clear.frame(width: 18, height: 1).accessibilityHidden(true)
                previewColumn(L("сейчас")).foregroundStyle(.secondary)
                previewColumn("+").fontWeight(.semibold).accessibilityLabel(L("В порции"))
                previewColumn(L("осталось")).foregroundStyle(.secondary)
            }
            .padding(.bottom, 6)
            Divider()
            ForEach(rows, id: \.kind) { row in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(row.kind.abbreviation)
                        .fontWeight(.semibold)
                        .foregroundStyle(row.kind.color)
                        .frame(width: 18, alignment: .leading)
                    previewColumn(row.formatted(row.current)).foregroundStyle(.secondary)
                    previewColumn(row.added.map { "+\(row.formatted($0))" } ?? "—")
                        .fontWeight(.semibold)
                    previewColumn(row.formatted(row.remaining))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.kind.title)
                .accessibilityValue(L("Сейчас %@, в порции %@, осталось %@", row.formatted(row.current), row.formatted(row.added), row.formatted(row.remaining)))
                if row.kind != .energy, let goals = dayGoals,
                   let current = row.current, let added = row.added, goals[keyPath: row.kind.goal] > 0 {
                    NutritionProgressBar(
                        progress: NutritionProgress(value: current + added, goal: goals[keyPath: row.kind.goal], mode: goals.goalMode),
                        color: row.kind.color, track: Color.primary.opacity(0.06), height: 4
                    )
                    .padding(.bottom, 6)
                }
                if row.kind != .carbs { Divider() }
            }
        }
        .expFont(.caption).monospacedDigit()
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(FoodSurface.field, in: .rect(cornerRadius: ExpCalcStyle.smallCardRadius))
    }

    private func previewColumn(_ value: String) -> some View {
        Text(value)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func preview(_ kind: NutritionInput) -> PortionPreviewRow {
        let nutrient = kind.nutrient
        let portions = visibleEntries.compactMap { entry in
            entry.product.diaryNutrient(nutrient, grams: entry.grams)
        }
        let pending = pendingItems.compactMap { $0.product.diaryNutrient(nutrient, grams: $0.grams) }
        let complete = portions.count == visibleEntries.count && pending.count == pendingItems.count
        let current = dayGoals != nil && complete ? finiteValue(portions.reduce(0, +) + pending.reduce(0, +)) : nil
        let contributions = additions.compactMap { $0.product.diaryNutrient(nutrient, grams: $0.grams) }
        let added = contributions.count == additions.count ? finiteValue(contributions.reduce(0, +)) : nil
        let remaining: Double?
        if let current, let added, let goal = dayGoals?[keyPath: kind.goal] {
            remaining = finiteValue(goal - current - added).map { max(0, $0) }
        } else {
            remaining = nil
        }
        return PortionPreviewRow(kind: kind, current: current, added: added, remaining: remaining)
    }
}

private struct PortionPreviewRow {
    let kind: NutritionInput
    let current: Double?
    let added: Double?
    let remaining: Double?

    func formatted(_ value: Double?) -> String {
        value.map { diaryNumber($0, digits: 0...(kind == .energy ? 0 : 1)) } ?? "—"
    }
}
