import ExpotionDesign
import SwiftUI

struct DiaryMealsView: View {
    let key: String
    let shownEntries: [Entry]
    let model: JournalModel
    let writer: any JournalWriting
    let addMeal: (MealType, [Entry]?) -> Void
    let edit: (Entry) -> Void
    let onMealsChanged: () -> Void
    @Binding var openMealSwipe: String?
    @Binding var mealRowFrames: [String: CGRect]
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var taps = Dictionary(uniqueKeysWithValues: MealType.allCases.map { ($0, MealArtwork.Tap(rare: false)) })
    @State private var collapsedMeals: Set<MealType> = []
    @Environment(RecordDeletionUndo.self) private var deletionUndo

    var body: some View {
        let groups = Dictionary(grouping: shownEntries) { $0.resolvedMeal ?? .breakfast }
        VStack(spacing: ExpCalcStyle.productCardSpacing) {
            ForEach(MealType.allCases, id: \.self) { meal in
                mealSection(meal, rows: groups[meal] ?? [])
            }
        }
        .onChange(of: key) { collapsedMeals.removeAll() }
    }

    private func mealSection(_ meal: MealType, rows: [Entry]) -> some View {
        let expanded = !collapsedMeals.contains(meal)
        let inset = ExpCalcStyle.diaryCardContentInset
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    guard !rows.isEmpty else { openSearch(meal); return }
                    if !reduceMotion { taps[meal] = .roll() }
                    let motion = expanded ? Animation.easeInOut(duration: 0.215) : .easeOut(duration: 0.33)
                    withAnimation(reduceMotion ? nil : motion) {
                        if expanded { collapsedMeals.insert(meal) }
                        else { collapsedMeals.remove(meal) }
                    }
                } label: {
                    HStack(spacing: 12) {
                        if let tap = taps[meal] {
                            MealArtwork(meal: meal, tap: tap)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(meal.title).expFont(.headline)
                                if !rows.isEmpty {
                                    ExpSymbol("chevron.down", size: 12, weight: .semibold)
                                        .foregroundStyle(.secondary).rotationEffect(.degrees(expanded ? 180 : 0))
                                }
                            }
                            if !rows.isEmpty {
                                Text(mealSummary(rows)).expFont(.caption).foregroundStyle(.secondary)
                            } else if model.loadedDay == key {
                                Text(L("Нет записей")).expFont(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("meal.\(meal.rawValue)")
                .accessibilityHint(rows.isEmpty ? L("Добавить продукт") : expanded ? L("Свернуть") : L("Раскрыть"))
                ExpPrimaryButton(title: L("Добавить продукт · %@", meal.title), icon: "plus", iconOnly: true, diameter: 44) {
                    openSearch(meal)
                }
                .accessibilityIdentifier("meal.add.\(meal.rawValue)")
            }
            .padding(.horizontal, inset).padding(.vertical, 12)
            if expanded {
                VStack(spacing: 0) {
                    ForEach(rows) { entry in
                        Divider().padding(.horizontal, inset)
                        entryCard(entry, meal: meal)
                    }
                }
                .clipShape(.rect(bottomLeadingRadius: ExpCalcStyle.largeCardRadius,
                                 bottomTrailingRadius: ExpCalcStyle.largeCardRadius))
                .transition(.opacity)
            }
        }
        .expCard(padding: 0)
    }

    private func mealSummary(_ rows: [Entry]) -> String {
        func total(_ field: KeyPath<Product, Double?>) -> String {
            let values = rows.compactMap { $0.product.diaryNutrient(field, grams: $0.grams) }
            guard values.count == rows.count else { return "—" }
            let precision = field == \Product.caloriesPer100g ? 0 : 1
            return diaryNumber(values.reduce(0, +), digits: 0...precision)
        }
        return L("%@ ккал  ·  Б %@  Ж %@  У %@", total(\.caloriesPer100g), total(\.proteinPer100g), total(\.fatPer100g), total(\.carbsPer100g))
    }

    private func openSearch(_ meal: MealType) {
        collapsedMeals.remove(meal)
        addMeal(meal, model.loadedDay == key && model.issue == nil ? model.entries : nil)
    }

    private func changeEntry(_ entry: Entry, to meal: MealType, duplicate: Bool = false) {
        Task {
            guard await model.change(entry, to: meal, duplicate: duplicate, using: writer) else { return }
            if model.loadedDay == entry.date { collapsedMeals.remove(meal) }
            onMealsChanged()
        }
    }

    private func deleteMealEntry(_ entry: Entry) {
        model.scheduleDeletion(entry, undo: deletionUndo, using: writer, onCommit: onMealsChanged)
    }

    private func entryCard(_ entry: Entry, meal: MealType) -> some View {
        let entryLayout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        let calorieLayout = textSize.isAccessibilitySize
            ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 5))
            : AnyLayout(VStackLayout(alignment: .trailing, spacing: 0))
        return HStack(spacing: 12) {
            Button { edit(entry) } label: {
                entryLayout {
                    VStack(alignment: .leading, spacing: 5) {
                        let brand = Text(ProductLimits.brand(entry.product.brand).map { " · \($0)" } ?? "")
                            .fontWeight(.regular).foregroundStyle(.secondary)
                        Text("\(ProductLimits.name(entry.product.name))\(brand)").expFont(.subheadline, weight: .regular)
                        Text(L("%@ г  ·  Б %@  Ж %@  У %@", diaryNumber(entry.grams, digits: 0...3), portion(\.proteinPer100g, entry), portion(\.fatPer100g, entry), portion(\.carbsPer100g, entry)))
                            .expFont(.caption).foregroundStyle(.secondary)
                    }
                    if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
                    calorieLayout {
                        Text(portion(\.caloriesPer100g, entry, digits: 0))
                            .expFont(.subheadline, weight: .medium)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(L("ккал")).expFont(.caption2).foregroundStyle(.secondary)
                    }.monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, ExpCalcStyle.diaryCardContentInset)
        .background(ExpCalcStyle.surface)
        .contextMenu {
            Menu(L("Перенести"), systemImage: "arrow.right") {
                ForEach(MealType.allCases.filter { $0 != meal }, id: \.self) { target in
                    Button(target.title) { changeEntry(entry, to: target) }
                        .accessibilityIdentifier("meal.move.\(target.rawValue)")
                }
            }
            Button(L("Дублировать"), systemImage: "plus.square.on.square") {
                changeEntry(entry, to: meal, duplicate: true)
            }
            Button(L("Удалить"), systemImage: "trash", role: .destructive) { deleteMealEntry(entry) }
                .tint(.red)
        }
        .tint(.primary)
        .recordSwipeDelete(.meal(entry.id), radius: 0, onPresentationChanged: { presented in
            if presented { openMealSwipe = entry.id }
            else if openMealSwipe == entry.id { openMealSwipe = nil }
        }) { deleteMealEntry(entry) }
        .disabled(model.changing.contains(entry.id))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            mealRowFrames[entry.id] = frame
        }
        .onDisappear {
            mealRowFrames[entry.id] = nil
            if openMealSwipe == entry.id { openMealSwipe = nil }
        }
    }

    private func portion(_ field: KeyPath<Product, Double?>, _ entry: Entry, digits: Int = 1) -> String {
        entry.product.diaryNutrient(field, grams: entry.grams).map {
            diaryNumber($0, digits: digits...digits)
        } ?? "—"
    }
}
