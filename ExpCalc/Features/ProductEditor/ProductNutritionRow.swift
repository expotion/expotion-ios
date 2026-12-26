import ExpotionDesign
import SwiftUI

struct ProductNutritionRow: View {
    let product: Product
    var portion: SearchPortion? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            FoodProductTitle(product: product, showAuthor: true)
            if let portion {
                if let serving = portion.preview(for: product) {
                    FoodProductNutrients(product: product, serving: serving)
                } else {
                    Text(portion.hint)
                        .expFont(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                FoodProductNutrients(product: product, serving: product.defaultServing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }
}

struct FoodProductTitle: View {
    let product: Product
    var showAuthor = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if showAuthor && product.isMine == true { MyProductMark() }
                Text(ProductLimits.name(product.name))
                    .expFont(.headline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let brand = ProductLimits.brand(product.brand) {
                Text(brand)
                    .expFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct FoodProductNutrients: View {
    let product: Product
    let serving: ProductServing?

    private var grams: Double { serving?.grams ?? 100 }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                unit(inline: true)
                nutrients(inline: true)
            }
            VStack(alignment: .leading, spacing: 4) {
                unit(inline: true)
                HStack(spacing: 6) { nutrients(inline: true) }
            }
            VStack(alignment: .leading, spacing: 4) {
                unit(inline: false)
                nutrients(inline: false)
            }
        }
        .expFont(.footnote).monospacedDigit()
    }

    private func unit(inline: Bool) -> some View {
        Text(serving?.defaultLabel ?? L("100 г"))
            .fixedSize(horizontal: inline, vertical: true)
            .foregroundStyle(.secondary)
    }

    private func nutrients(inline: Bool) -> some View {
        ForEach(NutritionInput.allCases) { kind in
            let value = product.diaryNutrient(kind.nutrient, grams: grams).map { value in
                "\(diaryNumber(value))\(kind == .energy ? L(" ккал") : "")"
            } ?? "—"
            Text(kind == .energy ? value : "\(kind.abbreviation) \(value)")
                .fontWeight(kind == .energy ? .semibold : .regular)
                .foregroundStyle(kind == .energy ? Color.primary : Color.secondary)
                .fixedSize(horizontal: inline, vertical: true)
                .accessibilityLabel("\(kind.title) \(value)")
        }
    }
}
