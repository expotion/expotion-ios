import ExpotionDomain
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
    @Environment(\.expUsesLargeLayout) private var large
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
            mealHeader(meal, rows: rows, expanded: expanded)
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

    private func mealHeader(_ meal: MealType, rows: [Entry], expanded: Bool) -> some View {
        let nutrients = rows.isEmpty ? nil : mealSummary(rows)
        let empty = model.loadedDay == key ? L("Нет записей") : ""
        let summary = nutrients?.summary ?? empty
        let spoken = nutrients?.spoken ?? empty
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Button {
                    toggle(meal, hasEntries: !rows.isEmpty)
                } label: {
                    if large {
                        let title = Text(meal.title).expFont(.headline)
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) {
                                artwork(meal)
                                title.fixedSize()
                                if !rows.isEmpty { disclosure(expanded) }
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    artwork(meal)
                                    if !rows.isEmpty { disclosure(expanded) }
                                }
                                title.fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    } else {
                        HStack(spacing: 12) {
                            artwork(meal)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(meal.title).expFont(.headline)
                                    if !rows.isEmpty { disclosure(expanded) }
                                }
                                if !summary.isEmpty {
                                    Text(summary).expFont(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                }
                .buttonStyle(.plain)
                .multilineTextAlignment(.leading)
                .accessibilityLabel(spoken.isEmpty ? meal.title : "\(meal.title), \(spoken)")
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("meal.\(meal.rawValue)")
                .accessibilityHint(rows.isEmpty ? L("Добавить продукт") : expanded ? L("Свернуть") : L("Раскрыть"))
                ExpPrimaryButton(title: L("Добавить продукт · %@", meal.title), icon: "plus", iconOnly: true, diameter: 44) {
                    openSearch(meal)
                }
                .accessibilityIdentifier("meal.add.\(meal.rawValue)")
            }
            if large, !summary.isEmpty {
                // Use the entire row below the artwork and add button. VoiceOver reads the button's full label.
                Text(nutrients?.largeSummary ?? empty)
                    .expFont(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { toggle(meal, hasEntries: !rows.isEmpty) }
                    .accessibilityHidden(true)
            }
        }
    }

    private func toggle(_ meal: MealType, hasEntries: Bool) {
        guard hasEntries else { openSearch(meal); return }
        if !reduceMotion { taps[meal] = .roll() }
        let expanded = !collapsedMeals.contains(meal)
        let motion = expanded ? Animation.easeInOut(duration: 0.215) : .easeOut(duration: 0.33)
        withAnimation(reduceMotion ? nil : motion) {
            if expanded { collapsedMeals.insert(meal) }
            else { collapsedMeals.remove(meal) }
        }
    }

    @ViewBuilder private func artwork(_ meal: MealType) -> some View {
        if let tap = taps[meal] { MealArtwork(meal: meal, tap: tap) }
    }

    private func disclosure(_ expanded: Bool) -> some View {
        ExpSymbol("chevron.down", size: 12, weight: .semibold)
            .foregroundStyle(.secondary).rotationEffect(.degrees(expanded ? 180 : 0))
            .accessibilityHidden(true)
    }

    private struct Nutrients {
        let calories: String
        let protein: String
        let fat: String
        let carbs: String

        var summary: String { L("%@ ккал  ·  Б %@  Ж %@  У %@", calories, protein, fat, carbs) }
        var largeSummary: String { L("%@ ккал", calories) + "\n" + macroLine }
        var macroLine: String {
            // Keep each abbreviation with its value when the text wraps.
            [L("Б") + "\u{00a0}" + protein, L("Ж") + "\u{00a0}" + fat, L("У") + "\u{00a0}" + carbs]
                .joined(separator: "  ")
        }
        var spoken: String {
            [L("%@ ккал", calories), L("Белки") + " " + L("%@ г", protein),
             L("Жиры") + " " + L("%@ г", fat), L("Углеводы") + " " + L("%@ г", carbs)]
                .joined(separator: ", ")
        }
    }

    private func mealSummary(_ rows: [Entry]) -> Nutrients {
        func total(_ field: KeyPath<Product, Double?>) -> String {
            let values = rows.compactMap { $0.product.diaryNutrient(field, grams: $0.grams) }
            guard values.count == rows.count else { return "—" }
            let precision = field == \Product.caloriesPer100g ? 0 : 1
            return diaryNumber(values.reduce(0, +), digits: 0...precision)
        }
        return Nutrients(calories: total(\.caloriesPer100g), protein: total(\.proteinPer100g),
                         fat: total(\.fatPer100g), carbs: total(\.carbsPer100g))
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
        let name = ProductLimits.name(entry.product.name)
        let brand = ProductLimits.brand(entry.product.brand).map { " · \($0)" } ?? ""
        let grams = diaryNumber(entry.grams, digits: 0...3)
        let nutrients = Nutrients(calories: portion(\.caloriesPer100g, entry, digits: 0),
                                  protein: portion(\.proteinPer100g, entry), fat: portion(\.fatPer100g, entry),
                                  carbs: portion(\.carbsPer100g, entry))
        let entryLayout = large
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return Button { edit(entry) } label: {
            entryLayout {
                VStack(alignment: .leading, spacing: 5) {
                    let brandText = Text(brand).fontWeight(.regular).foregroundStyle(.secondary)
                    Text("\(name)\(brandText)").expFont(.subheadline)
                    if large {
                        Text(L("%@ г", grams) + "\n" + nutrients.macroLine)
                            .expFont(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(L("%@ г  ·  Б %@  Ж %@  У %@", grams, nutrients.protein, nutrients.fat, nutrients.carbs))
                            .expFont(.caption).foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                if large {
                    Text(L("%@ ккал", nutrients.calories)).expFont(.subheadline, weight: .medium)
                        .monospacedDigit().fixedSize(horizontal: false, vertical: true)
                } else {
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(nutrients.calories).expFont(.subheadline, weight: .medium)
                        Text(L("ккал")).expFont(.caption2).foregroundStyle(.secondary)
                    }
                    .monospacedDigit().fixedSize()
                }
            }
            .frame(maxWidth: .infinity, minHeight: ExpCalcStyle.minimumTapSize, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .multilineTextAlignment(.leading)
        .accessibilityLabel([name + brand, L("%@ г", grams), nutrients.spoken].joined(separator: ", "))
        .accessibilityHint(L("Изменить"))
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
