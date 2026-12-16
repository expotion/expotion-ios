import ExpotionDesign
import SwiftUI

enum MealSearchAction: String, CaseIterable {
    case search, camera, barcode, voice, product, recipe

    var title: String {
        switch self {
        case .search: L("Поиск")
        case .camera: L("Камера")
        case .barcode: L("Штрихкод")
        case .voice: L("Голос")
        case .product: L("Создать")
        case .recipe: L("Блюдо")
        }
    }

    var symbol: String {
        switch self {
        case .search: "magnifyingglass"
        case .camera: "camera"
        case .barcode: "barcode.viewfinder"
        case .voice: "waveform.and.mic"
        case .product: "carrot"
        case .recipe: "book.closed"
        }
    }
}

struct MealSearchHeader: View {
    @Environment(\.featureAccess) private var features
    let count: Int
    let calories: String
    @Binding var meal: MealType
    let saving: Bool
    let showActions: Bool
    let review: () -> Void
    let finish: () -> Void
    let perform: (MealSearchAction) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirming = false
    @State private var displayedCalories: String?
    @State private var addition: BasketValue?

    private var actions: [MealSearchAction] {
        guard features.advancedSearch else { return [] }
        return MealSearchAction.allCases.filter { action in
            switch action {
            case .search: true
            case .camera, .barcode: features.barcode
            case .voice: features.voice
            case .product: features.products
            case .recipe: features.recipes
            }
        }
    }

    private struct BasketValue: Equatable {
        let count: Int
        let calories: String
    }

    var body: some View {
        VStack(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                headerRow(centered: true)
                headerRow(centered: false)
            }
            .padding(.horizontal, 18)
            if showActions, actions.count > 1 {
                ScrollView(.horizontal) {
                    MealActionRow() {
                        ForEach(actions, id: \.self) { action in
                            Button { perform(action) } label: {
                                VStack(spacing: 6) {
                                    ExpSymbol(action.symbol, size: 20, weight: .medium)
                                        .frame(width: 52, height: 44)
                                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
                                    Text(action.title).expFont(.caption2, weight: .medium)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                                .foregroundStyle(action == .search ? ExpCalcStyle.green : Color.primary)
                                .frame(minWidth: 52, maxWidth: .infinity)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("food.mode.\(action.rawValue)")
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                .defaultScrollAnchor(.center, for: .alignment)
            }
        }
        .padding(.top, 8)
        .onChange(of: BasketValue(count: count, calories: calories)) { old, new in
            guard new.count > old.count else {
                addition = nil
                confirming = false
                displayedCalories = nil
                return
            }
            displayedCalories = old.calories
            addition = new
        }
        .onDisappear {
            addition = nil
            confirming = false
            displayedCalories = nil
        }
        .task(id: addition) {
            guard let addition else { return }
            withAnimation(.easeOut(duration: 0.144)) { confirming = true }
            do {
                if !reduceMotion { try await Task.sleep(for: .milliseconds(54)) }
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.408)) {
                    displayedCalories = addition.calories
                }
                try await Task.sleep(for: .milliseconds(732))
                withAnimation(.easeInOut(duration: 0.24)) { confirming = false }
                self.addition = nil
                displayedCalories = nil
            } catch { return } // A new addition takes over both buttons.
        }
    }

    private func headerRow(centered: Bool) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Button(action: review) {
                    Text("\(count)")
                        .expFont(.headline)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.45)
                        .frame(maxWidth: 32, maxHeight: 32)
                        .foregroundStyle(.primary)
                        .opacity(confirming ? 0 : 1)
                        .overlay {
                            ExpSymbol("checkmark", size: 19, weight: .bold)
                                .foregroundStyle(.white)
                                .scaleEffect(reduceMotion || confirming ? 1 : 0.85)
                                .opacity(confirming ? 1 : 0)
                        }
                        .frame(width: 44, height: 44)
                        .background(ExpCalcStyle.green.opacity(confirming ? 1 : 0), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(L("Выбранные продукты"))
                .accessibilityValue("\(count)")
                .accessibilityIdentifier("food.basket")
                if count > 0 {
                    Button(action: review) {
                        ZStack {
                            // Move the entire value, including unchanged digits such as 0 → 110.
                            Text(displayedCalories ?? calories)
                                .expFont(.subheadline, weight: .semibold)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.55)
                                .frame(width: 50, height: 32)
                                .id(displayedCalories ?? calories)
                                .transition(reduceMotion ? .identity : .asymmetric(
                                    insertion: .move(edge: .bottom),
                                    removal: .move(edge: .top)
                                ))
                        }
                            .clipped()
                            .foregroundStyle(confirming ? Color.white : Color.primary)
                            .frame(width: 62, height: 44)
                            .clipShape(Capsule())
                            .background(ExpCalcStyle.green.opacity(confirming ? 1 : 0), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .accessibilityLabel(L("Калорий в выбранных продуктах"))
                    .accessibilityValue(L("%@ ккал", calories))
                    .accessibilityIdentifier("food.basket.calories")
                }
            }
            .frame(minWidth: centered ? 104 : nil, alignment: .leading)
            Spacer(minLength: 0)
            Menu {
                Picker(L("Приём пищи"), selection: $meal) {
                    ForEach(MealType.allCases, id: \.self) { value in
                        Text(value.title).tag(value)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(meal.title).expFont(.title3, weight: .semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    ExpSymbol("chevron.down", size: 12, weight: .semibold)
                }
                .frame(minHeight: 44)
            }
            .fixedSize(horizontal: centered, vertical: false)
            .tint(.primary)
            .accessibilityIdentifier("food.mealMenu")
            Spacer(minLength: 0)
            Group {
                if saving {
                    ProgressView().frame(height: 44)
                } else {
                    Button(action: finish) {
                        HStack(spacing: 5) {
                            ExpSymbol("checkmark", size: 15, weight: .semibold)
                            Text(L("Готово"))
                                .expFont(.subheadline, weight: .semibold)
                                .lineLimit(1).minimumScaleFactor(0.65)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .frame(width: centered ? 104 : 84, height: 44)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.tint(ExpCalcStyle.green).interactive(), in: .capsule)
                    .accessibilityLabel(L("Готово"))
                    .accessibilityHint(count == 0 ? L("Завершить") : L("Сохранить в дневник"))
                    .accessibilityIdentifier("food.finish")
                }
            }
            .frame(width: centered ? (count > 0 ? 112 : 104) : 84, alignment: .trailing)
        }
    }
}

/// Keep the same pitch across the row, including when a caption outgrows its icon.
private struct MealActionRow: Layout {
    private let spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        guard let widest = sizes.map(\.width).max() else { return .zero }
        let gaps = spacing * CGFloat(sizes.count - 1)
        return CGSize(width: ceil(widest) * CGFloat(sizes.count) + gaps,
                      height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let pitch = (bounds.width + spacing) / CGFloat(subviews.count)
        for (index, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX + CGFloat(index) * pitch, y: bounds.minY),
                       proposal: ProposedViewSize(width: pitch - spacing, height: bounds.height))
        }
    }
}
