import SwiftUI

enum MealSearchAction: String, CaseIterable {
    case search, camera, barcode, voice, product, recipe, weight

    var title: String {
        switch self {
        case .search: "Поиск"
        case .camera: "Камера"
        case .barcode: "Штрихкод"
        case .voice: "Голос/Текст"
        case .product: "Новый продукт"
        case .recipe: "Новое блюдо"
        case .weight: "Вес"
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
        case .weight: "scalemass"
        }
    }
}

struct MealSearchHeader: View {
    let count: Int
    @Binding var meal: MealType
    let saving: Bool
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
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(MealSearchAction.allCases, id: \.self) { action in
                        Button { perform(action) } label: {
                            VStack(spacing: 6) {
                                Image(systemName: action.symbol)
                                    .font(.title3.weight(.medium))
                                    .frame(width: 52, height: 44)
                                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
                                Text(action.title).expFont(.caption, weight: .medium)
                            }
                            .foregroundStyle(action == .search ? ExpCalcStyle.green : Color.primary)
                            .frame(minWidth: 64)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("food.mode.\(action.rawValue)")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
        .padding(.top, 8)
    }
}
