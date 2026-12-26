import ExpotionDesign
import SwiftUI

struct MealProductCard: View {
    let product: Product?
    let grams: Double?
    var fallbackName = ""
    var detail: String?
    var amount: Double?
    var unit: String?
    var loading = false
    var saved = false
    var error: String?
    var inlinePortion: QuickPortionField?
    let edit: () -> Void
    let search: () -> Void
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 6) {
                Button(action: search) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if !loading {
                            ExpSymbol(product == nil ? "exclamationmark" : "checkmark", size: 12)
                                .foregroundStyle(product == nil ? Color.orange : ExpCalcStyle.green)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(product?.name ?? fallbackName)
                                .expFont(.body, weight: .semibold).lineLimit(2)
                            if let product {
                                if let detail = ProductLimits.brand(product.brand) ?? detail {
                                    Text(detail).expFont(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            } else {
                                Text(loading ? L("Ищем в каталоге…") : L("Уточните продукт"))
                                    .expFont(.caption).foregroundStyle(loading ? Color.secondary : .orange)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if !saved {
                    if product != nil {
                        control(L("Редактировать порцию"), "pencil", edit)
                        control(L("Заменить продукт"), "arrow.left.arrow.right", search)
                    } else {
                        control(L("Найти продукт"), "magnifyingglass", search)
                    }
                    control(L("Убрать продукт"), "xmark", remove)
                }
            }
            Divider()
            if let inlinePortion {
                inlinePortion
            }
            if inlinePortion == nil || grams != nil {
                Button(action: product == nil ? search : edit) {
                    HStack(spacing: 5) {
                        if let product, let grams {
                            FoodProductNutrients(product: product, serving: ProductServing(key: "gram", quantity: grams, grams: grams))
                        } else {
                            if let grams {
                                Text(L("Порция %@ г", diaryNumber(grams)))
                            } else if let amount, let unit {
                                Text("\(diaryNumber(amount)) \(unit)")
                            }
                            if !loading {
                                Text(product == nil ? L("Найти или создать продукт") : L("Уточнить порцию"))
                                    .foregroundStyle(.orange)
                            }
                        }
                        Spacer(minLength: 0)
                        if !saved { ExpSymbol("chevron.right", size: 11).foregroundStyle(.secondary) }
                    }
                    .expFont(.footnote).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if let error { Text(error).expFont(.caption).foregroundStyle(.red) }
            if saved { Text(L("Сохранено")).foregroundStyle(.green) }
        }
        .mealCard()
        .voiceRecognitionGlow(active: loading)
        .disabled(saved)
    }

    private func control(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ExpSymbol(symbol, size: 13, weight: .semibold)
                .frame(width: ExpCalcStyle.dayControlSize, height: ExpCalcStyle.dayControlSize)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(title)
    }
}
