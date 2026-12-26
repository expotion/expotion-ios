import ExpotionDesign
import SwiftUI

struct RecipeContents: View {
    @Environment(\.featureAccess) private var features
    let recipe: Recipe
    let open: (Recipe.Ingredient) -> Void
    let edit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L("Состав"))
                Spacer()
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
                            Text(ProductLimits.name(line.product.name))
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Text(L("%@ г", formatServingNumber(line.grams)))
                                .monospacedDigit().foregroundStyle(.secondary).fixedSize()
                            ExpSymbol("chevron.right", size: 12, weight: .semibold)
                                .foregroundStyle(.tertiary)
                        }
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
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glass)
                .accessibilityIdentifier("recipe.edit")
            }
        }
    }
}
