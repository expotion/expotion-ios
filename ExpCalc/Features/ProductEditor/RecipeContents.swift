import ExpotionDesign
import SwiftUI

extension Notification.Name {
    static let recipeUpdated = Notification.Name("Expotion.recipeUpdated")
}

struct RecipeContents: View {
    let recipe: Recipe
    let open: (Recipe.Ingredient) -> Void
    let edit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Состав")
                Spacer()
                Text("Выход \(formatServingNumber(recipe.finishedWeight)) г")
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
                            Text("\(formatServingNumber(line.grams)) г")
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
            if recipe.product.isMine == true {
                Button(action: edit) {
                    Label("Редактировать блюдо", fixedSymbol: "pencil")
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glass)
                .accessibilityIdentifier("recipe.edit")
            }
        }
    }
}
