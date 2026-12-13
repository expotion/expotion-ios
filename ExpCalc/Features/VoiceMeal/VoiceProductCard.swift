import ExpotionDesign
import SwiftUI

struct VoiceProductCard: View {
    let row: VoiceRow
    let edit: () -> Void
    let search: () -> Void
    let remove: () -> Void

    private var loading: Bool {
        row.product == nil && row.query.count >= VoiceProductMatcher.minimumQueryLength && row.searchedName != row.query
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 6) {
                Button(action: search) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if !loading {
                            ExpSymbol(row.product == nil ? "exclamationmark" : "checkmark", size: 12)
                                .foregroundStyle(row.product == nil ? Color.orange : ExpCalcStyle.green)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.product?.name ?? row.name)
                                .expFont(.body, weight: .semibold).lineLimit(2)
                            if let product = row.product {
                                if let detail = ProductLimits.brand(product.brand) ?? row.cookingMethod {
                                    Text(detail).expFont(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            } else {
                                Text(loading ? "Ищем в каталоге…" : "Уточните продукт")
                                    .expFont(.caption).foregroundStyle(loading ? Color.secondary : .orange)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if !row.saved {
                    if row.product != nil {
                        control("Редактировать порцию", "pencil", edit)
                        control("Заменить продукт", "arrow.left.arrow.right", search)
                    } else {
                        control("Найти продукт", "magnifyingglass", search)
                    }
                    control("Убрать продукт", "xmark", remove)
                }
            }
            Divider()
            Button(action: row.product == nil ? search : edit) {
                HStack(spacing: 5) {
                    if let product = row.product, let grams = row.weight {
                        FoodProductNutrients(product: product, serving: ProductServing(key: "gram", quantity: grams, grams: grams))
                    } else {
                        if let grams = row.weight {
                            Text("Порция \(diaryNumber(grams)) г")
                        } else if let amount = row.amount, let unit = row.spokenUnit {
                            Text("\(diaryNumber(amount)) \(unit.label)")
                        }
                        if !loading {
                            Text(row.product == nil ? "Найти или создать продукт" : "Уточнить порцию")
                                .foregroundStyle(.orange)
                        }
                    }
                    Spacer(minLength: 0)
                    if !row.saved { ExpSymbol("chevron.right", size: 11).foregroundStyle(.secondary) }
                }
                .expFont(.footnote).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if let error = row.error { Text(error).expFont(.caption).foregroundStyle(.red) }
            if row.saved { Text("Сохранено").foregroundStyle(.green) }
        }
        .mealCard()
        .voiceRecognitionGlow(active: loading)
        .disabled(row.saved)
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

struct VoiceProductSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Capsule().frame(width: 144, height: 14)
            Capsule().frame(width: 93, height: 10)
            Divider()
            Capsule().frame(maxWidth: 236).frame(height: 12)
        }
        .foregroundStyle(.quaternary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mealCard()
        .voiceRecognitionGlow(active: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Определяем продукт")
    }
}
