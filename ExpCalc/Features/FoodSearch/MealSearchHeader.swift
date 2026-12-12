import ExpotionDesign
import SwiftUI

enum MealSearchAction: String, CaseIterable {
    case search, camera, barcode, voice, product, recipe

    var title: String {
        switch self {
        case .search: "Поиск"
        case .camera: "Камера"
        case .barcode: "Штрихкод"
        case .voice: "Голос"
        case .product: "Создать"
        case .recipe: "Блюдо"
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
    let count: Int
    @Binding var meal: MealType
    let saving: Bool
    let showActions: Bool
    let review: () -> Void
    let finish: () -> Void
    let perform: (MealSearchAction) -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Button(action: review) {
                    Text("\(count)")
                        .expFont(.headline)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.45)
                        .frame(maxWidth: 32, maxHeight: 32)
                        .foregroundStyle(ExpCalcStyle.green)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Выбранные продукты")
                .accessibilityValue("\(count)")
                .accessibilityIdentifier("food.basket")
                Spacer(minLength: 0)
                Menu {
                    Picker("Приём пищи", selection: $meal) {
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
                .tint(.primary)
                .accessibilityIdentifier("food.mealMenu")
                Spacer(minLength: 0)
                if saving {
                    ProgressView().frame(width: 44, height: 44)
                } else {
                    ExpIconButton(title: count == 0 ? "Завершить" : "Сохранить в дневник",
                                  icon: "checkmark", action: finish)
                        .accessibilityIdentifier("food.finish")
                }
            }
            .padding(.horizontal, 18)
            if showActions {
                ScrollView(.horizontal) {
                    MealActionRow() {
                        ForEach(MealSearchAction.allCases, id: \.self) { action in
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
