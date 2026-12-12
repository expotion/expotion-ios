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
    @State private var availableWidth: CGFloat = 0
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
                        .foregroundStyle(ExpCalcStyle.green)
                        .frame(minWidth: 28, minHeight: 28)
                        .overlay { Circle().stroke(ExpCalcStyle.green, lineWidth: 1.5) }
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
                        Image(systemName: "chevron.down").font(.caption.weight(.semibold))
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
                    HStack(alignment: .top, spacing: 6) {
                        ForEach(MealSearchAction.allCases, id: \.self) { action in
                            Button { perform(action) } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: action.symbol)
                                        .font(.title3.weight(.medium))
                                        .frame(width: 52, height: 44)
                                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
                                    Text(action.title).expFont(.caption, weight: .medium)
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
                    .frame(minWidth: max(0, availableWidth - 24))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
            }
        }
        .padding(.top, 8)
    }
}
