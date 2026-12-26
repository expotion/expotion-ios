import ExpotionDesign
import SwiftUI

struct MealProductCard: View {
    @Environment(\.expUsesLargeLayout) private var large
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
        let layout = large
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 6))
        VStack(alignment: .leading, spacing: 9) {
            layout {
                Button(action: search) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if !loading {
                            ExpSymbol(product == nil ? "exclamationmark" : "checkmark", size: 12)
                                .foregroundStyle(product == nil ? Color.orange : ExpCalcStyle.green)
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(product?.name ?? fallbackName)
                                .expFont(.body, weight: .semibold)
                                .fixedSize(horizontal: false, vertical: true)
                            if let product {
                                if let detail = ProductLimits.brand(product.brand) ?? detail {
                                    Text(detail).expFont(.caption).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            } else {
                                Text(loading ? L("Ищем в каталоге…") : L("Уточните продукт"))
                                    .expFont(.caption).foregroundStyle(loading ? Color.secondary : .orange)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: large ? 44 : nil, alignment: .leading)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .multilineTextAlignment(.leading)
                    .accessibilityHint(product == nil ? L("Найти продукт") : L("Заменить продукт"))
                if !saved {
                    HStack(spacing: large ? 16 : 6) {
                        if product != nil {
                            control(L("Редактировать порцию"), "pencil", edit)
                            control(L("Заменить продукт"), "arrow.left.arrow.right", search)
                        } else {
                            control(L("Найти продукт"), "magnifyingglass", search)
                        }
                        control(L("Убрать продукт"), "xmark", remove)
                    }
                }
            }
            Divider()
            if let inlinePortion {
                inlinePortion
            }
            if grams != nil || (inlinePortion == nil && (!loading || (amount != nil && unit != nil))) {
                Button(action: product == nil ? search : edit) {
                    HStack(spacing: 5) {
                        if let product, let grams {
                            FoodProductNutrients(product: product, serving: ProductServing(key: "gram", quantity: grams, grams: grams))
                        } else {
                            layout {
                                if let grams {
                                    Text(L("Порция %@ г", diaryNumber(grams)))
                                } else if let amount, let unit {
                                    Text("\(diaryNumber(amount)) \(unit)")
                                }
                                if !loading {
                                    Text(product == nil ? L("Найти или создать продукт") : L("Уточнить порцию"))
                                        .foregroundStyle(large ? Color.primary : .orange)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                        if !saved { ExpSymbol("chevron.right", size: 11).foregroundStyle(.secondary).accessibilityHidden(true) }
                    }
                    .multilineTextAlignment(.leading)
                    .expFont(.footnote)
                    .frame(minHeight: large ? 44 : nil)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityHint(product == nil ? L("Найти продукт") : L("Редактировать порцию"))
            }
            if let error { Text(error).expFont(.caption).foregroundStyle(.red) }
            if saved { Text(L("Сохранено")).foregroundStyle(.green) }
        }
        .mealCard()
        .voiceRecognitionGlow(active: loading)
        .disabled(saved)
    }

    private func control(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        let size = large ? ExpCalcStyle.minimumTapSize : ExpCalcStyle.dayControlSize
        return Button(action: action) {
            ExpSymbol(symbol, size: large ? 17 : 13, weight: .semibold)
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(title)
        .accessibilityValue(product?.name ?? fallbackName)
    }
}
