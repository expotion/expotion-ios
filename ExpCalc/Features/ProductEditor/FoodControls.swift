import ExpotionDesign
import SwiftUI

struct MealPicker: View {
    @Binding var selection: MealType?
    let initial: MealType?
    @Environment(\.expUsesLargeLayout) private var large

    var body: some View {
        TimelineView(.everyMinute) { context in
            let current = selection ?? initial ?? MealType.inferred(at: context.date)
            let binding = Binding(get: { current }, set: { selection = $0 })
            if large {
                ExpChoiceList(title: L("Приём пищи"), options: MealType.allCases, selection: binding,
                              label: { $0.title }, identifier: { "food.meal." + $0.rawValue })
            } else {
                Picker(L("Приём пищи"), selection: binding) {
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
}

enum FoodSurface {
    static let field = Color(.secondarySystemGroupedBackground)
    static let canvas = Color(.systemGroupedBackground)
}

/// Keep each measured value intact. Long labels get their own line.
struct FoodValueLine: View {
    let title: String
    let value: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(title).fixedSize().foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(value).monospacedDigit().fixedSize()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.secondary)
                Text(value).monospacedDigit()
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

struct FoodPageHeader<Actions: View>: View {
    @Environment(\.expUsesLargeLayout) private var large
    let title: String?
    var dish = false
    var editDish: (() -> Void)? = nil
    var editProduct: (() -> Void)? = nil
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                if !large || title == nil { heading }
                Spacer(minLength: 0)
                actions()
            }
            if large, title != nil { heading }
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
    }

    private var heading: some View {
        HStack(spacing: 6) {
            if let title {
                if dish {
                    ExpSymbol(MealSearchAction.recipe.symbol, size: 15, weight: .medium)
                        .accessibilityHidden(true)
                }
                Text(dish ? L("Блюдо") : editProduct == nil ? title : L("Продукт"))
                    .expFont(.title2, weight: .semibold)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            if let edit = editDish ?? editProduct {
                Button(action: edit) {
                    MyDishSticker().frame(minWidth: dish ? 75 : 50, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(dish ? L("Редактировать моё блюдо") : L("Редактировать мой продукт"))
                .accessibilityIdentifier(dish ? "recipe.mine" : "product.mine")
            }
        }
        .frame(minHeight: ExpCalcStyle.searchControlSize)
    }
}

// The system's capsule control size can clip multi-line labels at accessibility sizes.
extension View {
    func foodSecondaryAction() -> some View {
        modifier(FoodActionStyle())
    }

    func foodActionLabel(minHeight: CGFloat) -> some View {
        modifier(FoodActionLabelStyle(minHeight: minHeight))
    }
}

private struct FoodActionLabelStyle: ViewModifier {
    @Environment(\.expUsesLargeLayout) private var large
    let minHeight: CGFloat

    func body(content: Content) -> some View {
        // Keep padding inside the control's hit target, including the blank area next to a wrapped title.
        content
            .lineLimit(nil)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, large ? 12 : 0)
            .padding(.vertical, large ? 10 : 0)
            .frame(maxWidth: .infinity, minHeight: large ? ExpCalcStyle.minimumTapSize : minHeight)
            .contentShape(Rectangle())
    }
}

private struct FoodActionStyle: ViewModifier {
    @Environment(\.expUsesLargeLayout) private var large

    func body(content: Content) -> some View {
        if large {
            content
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: ExpCalcStyle.mediumCardRadius))
        } else {
            content.buttonStyle(.glass)
        }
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
