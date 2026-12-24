import ExpotionDesign
import SwiftUI

struct FoodSearchResults: View {
    @Environment(\.featureAccess) private var features
    @Environment(RecordDeletionUndo.self) private var deletionUndo
    let api: APIClient
    let model: FoodSearchModel
    @Bindable var navigation: FoodSearchCoordinator
    @FocusState.Binding var searching: Bool
    let collecting: Bool
    let excludingProductID: String?
    let resolving: Bool
    let choose: (Product) -> Void
    let onQuickAdd: (Product, Double) -> Void

    private static let placeholderInset: CGFloat = 45
    private var term: String { model.term }

    var body: some View {
        ScrollView {
            searchContent.padding(.horizontal, 18)
        }
        .scrollPosition($navigation.resultScroll)
        .onScrollPhaseChange { _, phase in
            if phase == .interacting {
                navigation.hasScrolledSearch = true
                // The keyboard may be offscreen while the text field still has focus.
                // Only an actual user drag should reveal the meal actions.
                if collecting && searching { searching = false }
            }
        }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            max(0, geometry.contentOffset.y + geometry.contentInsets.top)
        } action: { _, offset in
            navigation.updateOffset(offset)
        }
        .onAppear(perform: navigation.restoreScroll)
        .scrollDismissesKeyboard(collecting && searching ? .immediately : .interactively)
    }

    private var searchContent: some View {
        let products = model.results { deletionUndo.isHidden(.meal($0)) }.filter { $0.id != excludingProductID }
        return LazyVStack(alignment: .leading, spacing: ExpCalcStyle.productCardSpacing) {
            if !products.isEmpty {
                if !collecting && term.isEmpty {
                    Text(L("История продуктов"))
                        .expFont(.caption, weight: .medium).foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                }
                ForEach(products, id: \.id) { product in
                    resultCard(product)
                }
            } else if model.isLoading {
                ProgressView(term.isEmpty && !model.onlyMine ? L("Загружаем историю") : L("Ищем продукты"))
                    .frame(maxWidth: .infinity).padding(.vertical, Self.placeholderInset)
            } else if collecting && term.isEmpty && !model.onlyMine && model.historyLoaded {
                VStack(spacing: 6) {
                    IllustrationSprite(art: .emptyHistory)
                        .frame(width: 108, height: 108)
                    Text(L("Тут пока пусто"))
                        .expFont(.headline, weight: .semibold)
                        .accessibilityIdentifier("food.emptyHistory")
                    Text(L("Добавьте и сохраните ваш первый приём пищи, чтобы появилась история."))
                        .expFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 300)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
            } else {
                Text(term.isEmpty ? (model.onlyMine ? L("Вы ещё не создали продукты или блюда") : L("В истории пока нет продуктов")) : L("По запросу «%@» ничего нет", term))
                    .expFont(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).multilineTextAlignment(.center)
                    .padding(.vertical, Self.placeholderInset)
            }

        }
        .padding(.bottom, 12)
        .disabled(resolving)
    }

    private func resultCard(_ product: Product) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    navigation.quickID = nil
                    choose(product)
                } label: {
                    ProductNutritionRow(product: product, portion: model.input.portion)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("food.result.\(product.id)")
                if collecting && features.advancedSearch {
                    Button {
                        searching = false
                        navigation.quickID = navigation.quickID == product.id ? nil : product.id
                    } label: {
                        Image(systemName: navigation.quickID == product.id ? "minus.circle" : "plus.circle")
                            .font(.system(size: 32, weight: .light))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ExpCalcStyle.green)
                    .accessibilityLabel(navigation.quickID == product.id ? L("Свернуть") : L("Добавить %@", product.name))
                    .accessibilityIdentifier("food.quick.\(product.id)")
                }
            }
            if features.advancedSearch && navigation.quickID == product.id {
                Divider()
                QuickPortion(product: product, api: api, portion: model.input.portion) { grams in
                    onQuickAdd(product, grams)
                }
                .id(product.id)
            }
        }
        .padding(13)
        .background(FoodSurface.field, in: .rect(cornerRadius: ExpCalcStyle.smallCardRadius))
    }
}
