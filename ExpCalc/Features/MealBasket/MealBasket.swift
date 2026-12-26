import ExpotionDesign
import SwiftUI

// Keep successful portions across partial retries. A dictation can span several rows.
struct TrainingCorrections {
    private var examples: [UUID: TrainingExample] = [:]

    mutating func record(_ example: TrainingExample?, product: Product, grams: Double) {
        guard let example else { return }
        examples[example.requestId, default: example].confirmed.append(.init(name: product.name, grams: grams))
    }

    mutating func flush(to callback: ((TrainingExample) -> Void)?) {
        for example in examples.values { callback?(example) }
        examples.removeAll()
    }
}

@MainActor
@Observable
final class MealBasket {
    struct Item: Identifiable {
        let id = UUID()
        var product: Product
        var grams: Double
        let sampleID: UUID?
        let voiceInputID: UUID?
        var trainingExample: TrainingExample? = nil

        var calories: Double? {
            product.diaryNutrient(\.caloriesPer100g, grams: grams)
        }
    }

    private(set) var items: [Item] = []
    private(set) var saving = false

    var calorieTotal: String {
        let calories = items.compactMap(\.calories)
        guard calories.count == items.count else { return "—" }
        return diaryNumber(calories.reduce(0, +), digits: 0...0)
    }

    func replaceProduct(_ product: Product) {
        guard !saving else { return }
        for index in items.indices where items[index].product.id == product.id {
            items[index].product = product
        }
    }

    private let inputCounter: FoodInputCounter

    init(inputCounter: FoodInputCounter = FoodInputCounter()) {
        self.inputCounter = inputCounter
    }

    @ObservationIgnored var onTrainingExample: ((TrainingExample) -> Void)?
    @ObservationIgnored private var corrections = TrainingCorrections()
    private var savedEntries: [UUID: [String]] = [:]

    func add(_ product: Product, grams: Double, sampleID: UUID? = nil) {
        add(Item(product: product, grams: grams, sampleID: sampleID, voiceInputID: nil))
    }

    func add(_ item: Item) {
        guard !saving, item.grams.isFinite, item.grams > 0 else { return }
        items.append(item)
    }

    func update(_ id: UUID, grams: Double) {
        guard !saving, grams.isFinite, grams > 0,
              let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].grams = grams
    }

    func remove(_ id: UUID) {
        guard !saving else { return }
        items.removeAll { $0.id == id }
    }

    func save(api: APIClient, day: String, meal: MealType) async throws {
        try await saveEntries { item in
            let product = try await materializeMealProduct(item.product, api: api)
            return try await api.diaryRepository.addEntry(productID: product.id, grams: item.grams, date: day, meal: meal, voiceSampleID: item.sampleID).id
        } confirm: { sampleID, entryIDs in
            await api.voiceRemote.confirm(sampleID: sampleID, entryIDs: entryIDs)
        }
    }

    // Only confirmed rows leave the draft. A retry starts at the first unconfirmed row.
    func saveEntries(using write: (Item) async throws -> String,
                     confirm: (UUID, [String]) async -> Void) async throws {
        guard !saving else { throw APIError.invalidRequest }
        saving = true
        defer { saving = false }
        while let item = items.first {
            try Task.checkCancellation()
            let entryID = try await write(item)
            corrections.record(item.trainingExample, product: item.product, grams: item.grams)
            inputCounter.record(voiceInputID: item.voiceInputID)
            if let id = item.sampleID { savedEntries[id, default: []].append(entryID) }
            items.removeFirst()
        }
        corrections.flush(to: onTrainingExample)
        for (id, entries) in savedEntries { await confirm(id, entries) }
        savedEntries.removeAll()
    }
}

struct MealBasketView: View {
    let basket: MealBasket
    let meal: MealType

    @Environment(\.dismiss) private var dismiss
    @Environment(\.expUsesLargeLayout) private var large
    @State private var invalid: Set<UUID> = []

    private var summary: String {
        guard !basket.items.isEmpty else { return L("Нет продуктов") }
        return invalid.isEmpty ? L("%@ ккал", basket.calorieTotal) : L("— ккал")
    }

    var body: some View {
        VStack(spacing: large ? 8 : 16) {
            HStack(spacing: 12) {
                if !large { heading }
                Spacer(minLength: 0)
                ExpIconButton(title: L("Вернуться к поиску"), icon: "chevron.down") { dismiss() }
                    .disabled(!invalid.isEmpty)
                    .accessibilityIdentifier("food.basket.close")
            }
            .padding(.horizontal, 18)
            .padding(.top, large ? 8 : 20)

            if basket.items.isEmpty && !large {
                ContentUnavailableView {
                    Label(L("Выбери продукты в поиске"), fixedSymbol: "magnifyingglass", size: 48)
                }
            } else {
                entries
            }
        }
        .disabled(basket.saving)
        .interactiveDismissDisabled(basket.saving || !invalid.isEmpty)
        .presentationDetents(large ? [.large] : [.medium, .large])
        .presentationBackground(ExpCalcStyle.canvas)
    }

    private var entries: some View {
        // With a number pad open, only the close button needs to stay pinned.
        ScrollView {
            VStack(alignment: .leading, spacing: ExpCalcStyle.productCardSpacing) {
                if large { heading }
                if basket.items.isEmpty {
                    Label(L("Выбери продукты в поиске"), fixedSymbol: "magnifyingglass", size: 32)
                        .expFont(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                }
                ForEach(basket.items) { item in
                    BasketRow(item: item, change: { grams in
                        if let grams {
                            invalid.remove(item.id)
                            basket.update(item.id, grams: grams)
                        } else {
                            invalid.insert(item.id)
                        }
                    }, remove: {
                        invalid.remove(item.id)
                        basket.remove(item.id)
                    })
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(meal.title).expFont(.title2, weight: .semibold)
                .accessibilityAddTraits(.isHeader)
            Text(summary).expFont(.subheadline).foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private struct BasketRow: View {
        let item: MealBasket.Item
        let change: (Double?) -> Void
        let remove: () -> Void
        @Environment(\.expUsesLargeLayout) private var large
        @State private var input: String?

        private var value: Double? {
            guard let input else { return item.grams }
            guard input.count <= 24, input.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," }),
                  let grams = Double(input.replacingOccurrences(of: ",", with: ".")),
                  grams.isFinite, grams > 0, grams <= 100_000 else { return nil }
            return grams
        }

        var body: some View {
            let layout = large
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 10))
            VStack(alignment: .leading, spacing: 6) {
                layout {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ProductLimits.name(item.product.name)).expFont(.headline)
                        if let brand = ProductLimits.brand(item.product.brand) {
                            Text(brand).expFont(.caption).foregroundStyle(.secondary)
                        }
                        let calories = value == nil ? nil : item.calories
                        let label = L("%@ ккал", calories.map { diaryNumber($0, digits: 0...0) } ?? "—")
                        if large {
                            MealTextLabel(text: label, role: .calories)
                        } else {
                            Text(label).expFont(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    HStack(spacing: 8) {
                        HStack(spacing: 4) {
                            TextField(L("Вес"), text: Binding(
                                get: { input ?? item.grams.formatted(.number.grouping(.never)) },
                                set: { input = $0; change(value) }
                            ))
                            .expFont(.body)
                            .keyboardType(.decimalPad)
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel(L("Вес в граммах, %@", item.product.name))
                            .accessibilityIdentifier("food.basket.grams")
                            Text(L("г")).expFont(.body).foregroundStyle(.secondary)
                                .fixedSize().accessibilityHidden(true)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, large ? 6 : 0)
                        .frame(width: large ? nil : 100)
                        .frame(minHeight: 44)
                        .background(ExpCalcStyle.canvas, in: .rect(cornerRadius: ExpCalcStyle.smallCardRadius))

                        Button(role: .destructive, action: remove) {
                            ExpSymbol("trash")
                                .foregroundStyle(.red)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("Убрать %@", item.product.name))
                        .accessibilityIdentifier("food.basket.remove")
                    }
                }
                if value == nil {
                    Text(L("Укажи вес больше нуля и до 100 000 г")).expFont(.caption).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .mealCard()
        }
    }
}
