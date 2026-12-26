import ExpotionDesign
import SwiftUI

struct RecipeContents: View {
    @Environment(\.featureAccess) private var features
    @Environment(\.expUsesLargeLayout) private var large
    let recipe: Recipe
    let open: (Recipe.Ingredient) -> Void
    let edit: () -> Void

    var body: some View {
        let layout = large
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout())
        VStack(alignment: .leading, spacing: 10) {
            layout {
                Text(L("Состав"))
                    .accessibilityAddTraits(.isHeader)
                if !large { Spacer() }
                Text(L("Выход %@ г", formatServingNumber(recipe.finishedWeight)))
            }
            .expFont(.subheadline, weight: .medium)
            .foregroundStyle(.secondary)
            VStack(spacing: 0) {
                ForEach(recipe.ingredients) { line in
                    if line.id != recipe.ingredients.first?.id { Divider() }
                    Button {
                        open(line)
                    } label: {
                        HStack(spacing: 10) {
                            layout {
                                Text(ProductLimits.name(line.product.name))
                                    .fixedSize(horizontal: false, vertical: true)
                                if !large { Spacer(minLength: 0) }
                                Text(L("%@ г", formatServingNumber(line.grams)))
                                    .monospacedDigit().foregroundStyle(.secondary)
                                    .fixedSize(horizontal: !large, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .multilineTextAlignment(.leading)
                            ExpSymbol("chevron.right", size: 12, weight: .semibold)
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .padding(.vertical, large ? 12 : 4)
                        .frame(minHeight: 46)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("recipe.ingredient." + line.product.id)
                }
            }
            .padding(.horizontal, 12)
            .background(FoodSurface.field, in: .rect(cornerRadius: ExpCalcStyle.smallCardRadius))
            if features.recipes && recipe.product.isMine == true {
                Button(action: edit) {
                    Label(L("Редактировать блюдо"), fixedSymbol: "pencil")
                        .foodActionLabel(minHeight: 36)
                }
                .foodSecondaryAction()
                .accessibilityIdentifier("recipe.edit")
            }
        }
    }
}
