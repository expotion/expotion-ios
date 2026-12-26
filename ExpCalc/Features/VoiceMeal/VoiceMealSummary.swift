import ExpotionDesign
import SwiftUI

struct VoiceMealSummary: View {
    let api: APIClient
    let day: String
    let rows: [VoiceRow]
    var pendingItems: [MealBasket.Item] = []

    @Environment(\.expUsesLargeLayout) private var large
    @Environment(RecordDeletionUndo.self) private var deletionUndo
    @State private var entries: [Entry] = []
    @State private var goals: Goals?

    private var countLabel: String {
        let count = rows.count
        if count == 1 { return L("1 продукт") }
        switch (count % 100, count % 10) {
        case (11...14, _): return L("%lld продуктов", count)
        case (_, 1): return L("%lld продукт", count)
        case (_, 2...4): return L("%lld продукта", count)
        default: return L("%lld продуктов", count)
        }
    }

    private var additions: [(product: Product, grams: Double)] {
        rows.compactMap { row in
            guard !row.saved, let product = row.product, let weight = row.weight else { return nil }
            return (product, weight)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            let header = large
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(spacing: 8))
            header {
                Text(L("Итого за приём пищи"))
                if !large { Spacer(minLength: 0) }
                Text(countLabel).monospacedDigit()
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .expFont(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider()
            PortionNutritionPreview(
                additions: additions,
                visibleEntries: entries.filter { !deletionUndo.isHidden(.meal($0.id)) },
                pendingItems: pendingItems,
                dayGoals: goals
            )
        }
        .background(FoodSurface.field, in: .rect(cornerRadius: ExpCalcStyle.smallCardRadius))
        .accessibilityIdentifier("voice.meal.summary")
        .task(id: rows.filter(\.saved).map(\.id)) {
            let cachedEntries = await api.diary.cachedEntries(day)
            let cachedGoals = await api.diary.cachedGoals(day)?.daily
            guard !Task.isCancelled else { return }
            if let cachedEntries, let cachedGoals {
                entries = cachedEntries
                goals = cachedGoals
                return
            }
            async let result = api.diaryRepository.entries(date: day)
            async let targets = api.goalsRepository.goals(date: day)
            guard let (loaded, snapshot) = try? await (result, targets), !Task.isCancelled else { return }
            entries = loaded
            goals = snapshot.daily
        }
    }
}
