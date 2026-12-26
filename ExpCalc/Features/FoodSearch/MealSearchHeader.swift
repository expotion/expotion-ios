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
    @Environment(\.expUsesLargeLayout) private var large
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
                VStack(spacing: 8) {
                    mealMenu
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            basketButtons
                            Spacer(minLength: 0)
                            finishButton()
                        }
                        VStack(spacing: 8) {
                            basketButtons
                            finishButton()
                        }
                    }
                }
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
                            .accessibilityLabel(action.title)
                            .accessibilityAddTraits(action == .search ? .isSelected : [])
                            .accessibilityIdentifier("food.mode.\(action.rawValue)")
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                }
                .scrollIndicators(large ? .automatic : .hidden)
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
        let side: CGFloat? = centered ? (count > 0 ? 112 : 104) : nil
        return HStack(spacing: 8) {
            basketButtons.frame(minWidth: side, alignment: .leading)
            Spacer(minLength: 0)
            mealMenu
            Spacer(minLength: 0)
            finishButton(centered: centered).frame(minWidth: side, alignment: .trailing)
        }
    }

    private var basketButtons: some View {
        HStack(spacing: 6) {
            Button(action: review) {
                Text("\(count)")
                    .expFont(.headline)
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .opacity(confirming ? 0 : 1)
                    .overlay {
                        ExpSymbol("checkmark", size: 19, weight: .bold)
                            .foregroundStyle(.white)
                            .scaleEffect(reduceMotion || confirming ? 1 : 0.85)
                            .opacity(confirming ? 1 : 0)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(ExpCalcStyle.green.opacity(confirming ? 1 : 0), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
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
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .id(displayedCalories ?? calories)
                            .transition(reduceMotion ? .identity : .asymmetric(
                                insertion: .move(edge: .bottom),
                                removal: .move(edge: .top)
                            ))
                    }
                    .clipped()
                    .foregroundStyle(confirming ? Color.white : Color.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(minWidth: 62, minHeight: 44)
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
    }

    private var mealMenu: some View {
        Menu {
            Picker(L("Приём пищи"), selection: $meal) {
                ForEach(MealType.allCases, id: \.self) { value in
                    Text(value.title).tag(value)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(meal.title).expFont(.title3, weight: .semibold)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                ExpSymbol("chevron.down", size: 12, weight: .semibold)
            }
            .frame(minHeight: 44)
        }
        .tint(.primary)
        .accessibilityLabel(meal.title)
        .accessibilityHint(L("Приём пищи"))
        .accessibilityIdentifier("food.mealMenu")
    }

    @ViewBuilder
    private func finishButton(centered: Bool = false) -> some View {
        if saving {
            ProgressView().frame(minWidth: 44, minHeight: 44)
        } else {
            Button(action: finish) {
                HStack(spacing: 5) {
                    ExpSymbol("checkmark", size: 15, weight: .semibold)
                    Text(L("Готово"))
                        .expFont(.subheadline, weight: .semibold)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, large ? 14 : 8)
                .padding(.vertical, 6)
                .frame(minWidth: centered ? 104 : 84, minHeight: 44)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(ExpCalcStyle.green).interactive(), in: .capsule)
            .accessibilityLabel(L("Готово"))
            .accessibilityHint(count == 0 ? L("Завершить") : L("Сохранить в дневник"))
            .accessibilityIdentifier("food.finish")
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
