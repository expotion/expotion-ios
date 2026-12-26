import ExpotionDesign
import SwiftUI

struct MealPicker: View {
    @Binding var selection: MealType?
    let initial: MealType?

    var body: some View {
        TimelineView(.everyMinute) { context in
            let current = selection ?? initial ?? MealType.inferred(at: context.date)
            Picker(L("Приём пищи"), selection: Binding(get: { current }, set: { selection = $0 })) {
                ForEach(MealType.allCases, id: \.self) { meal in
                    Text(meal.title).tag(meal)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.mini)
            .accessibilityIdentifier("food.meal")
        }
    }
}

enum FoodSurface {
    static let field = Color(.secondarySystemGroupedBackground)
    static let canvas = Color(.systemGroupedBackground)
}

struct FoodPageHeader<Actions: View>: View {
    let title: String?
    var dish = false
    var editDish: (() -> Void)? = nil
    var editProduct: (() -> Void)? = nil
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(alignment: .top) {
            if dish {
                HStack(spacing: 6) {
                    ExpSymbol(MealSearchAction.recipe.symbol, size: 15, weight: .medium)
                    Text(L("Блюдо"))
                        .expFont(.title2, weight: .semibold)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .accessibilityAddTraits(.isHeader)
                    if let editDish {
                        Button(action: editDish) { MyDishSticker().frame(minWidth: 75, minHeight: 44, alignment: .leading).contentShape(Rectangle()) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L("Редактировать моё блюдо"))
                            .accessibilityIdentifier("recipe.mine")
                    }
                }
                .frame(minHeight: ExpCalcStyle.searchControlSize)
            } else if let editProduct {
                HStack(spacing: 6) {
                    Text(L("Продукт"))
                        .expFont(.title2, weight: .semibold)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .accessibilityAddTraits(.isHeader)
                    Button(action: editProduct) {
                        MyDishSticker().frame(minWidth: 50, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Редактировать мой продукт"))
                    .accessibilityIdentifier("product.mine")
                }
                .frame(minHeight: ExpCalcStyle.searchControlSize)
            } else if let title {
                Text(title)
                    .expFont(.title2, weight: .semibold)
                    .frame(minHeight: ExpCalcStyle.searchControlSize)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            actions()
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
    }
}

struct FoodIconButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .frame(width: ExpCalcStyle.searchControlSize, height: ExpCalcStyle.searchControlSize)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(title)
    }
}
