import ExpotionDesign
import SwiftUI

struct FoodAmountForm: View {
    @Environment(\.featureAccess) private var features
    @Environment(\.expUsesLargeLayout) private var large
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(RecordDeletionUndo.self) private var deletionUndo
    private let original: Product
    @State private var recipe: Recipe?
    @State private var editingRecipe: Recipe?
    @State private var ingredient: Recipe.Ingredient?
    @State private var recipeFailure: String?
    @State private var retry = 0
    @State private var copySource: Product?
    @State private var editingProduct: Product?
    @State private var changedProducts: [String: Product] = [:]
    @State private var edited: Product?
    private var product: Product { edited ?? original }
    let title: String
    let buttonTitle: String
    let diary: PortionDiary
    let onBack: (() -> Void)?
    let backToDraft: Bool
    let onClose: () -> Void
    let onDelete: (() async throws -> Void)?
    let onSubmit: (Product, Double, MealType) async throws -> Void
    let onCopy: ((Product) -> Void)?
    let showsMealPicker: Bool
    let initialMeal: MealType?
    @State private var chosenMeal: MealType?
    @Binding private var draftMeal: MealType?
    @Binding private var draftGrams: String?

    @State private var pendingPortion: SearchPortion?
    @State private var selection: PortionSelection
    @State private var saving = false
    @State private var failure: String?
    @State private var dayEntries: [Entry] = []
    @State private var dayGoals: Goals?
    @State private var confirmingDelete = false
    @FocusState private var amountFocused: Bool

    init(
        product: Product,
        title: String,
        buttonTitle: String,
        initialGrams: Double? = nil,
        searchPortion: SearchPortion? = nil,
        initialMeal: MealType? = nil,
        showsMealPicker: Bool = true,
        onCopy: ((Product) -> Void)? = nil,
        diary: PortionDiary,
        onBack: (() -> Void)? = nil,
        backToDraft: Bool = false,
        onClose: @escaping () -> Void,
        onDelete: (() async throws -> Void)? = nil,
        draftGrams: Binding<String?> = .constant(nil),
        draftMeal: Binding<MealType?> = .constant(nil),
        onSubmit: @escaping (Product, Double, MealType) async throws -> Void
    ) {
        self.original = product
        self.title = title
        self.buttonTitle = buttonTitle
        self.diary = diary
        self.onBack = onBack
        self.backToDraft = backToDraft
        self.onClose = onClose
        self.onDelete = onDelete
        self.onSubmit = onSubmit
        self.initialMeal = initialMeal
        self.showsMealPicker = showsMealPicker
        self.onCopy = onCopy
        _draftMeal = draftMeal
        _chosenMeal = State(initialValue: draftMeal.wrappedValue)
        _draftGrams = draftGrams
        _dayEntries = State(initialValue: diary.snapshot?.entries ?? [])
        _dayGoals = State(initialValue: diary.snapshot?.entries == nil ? nil : diary.snapshot?.goals)
        let text = draftGrams.wrappedValue ?? initialGrams.map { $0.formatted(.number.grouping(.never)) } ?? ""
        let draft = searchPortion?.draft(for: product)
        _selection = State(initialValue: PortionSelection(grams: draft?.input ?? text, selectedServing: draft?.selected))
        _pendingPortion = State(initialValue: draft?.pending)
    }

    private var amount: Double? { selection.amount }
    private var defaultServing: ProductServing? { product.defaultServing ?? selection.detailedServing }
    private var servingOptions: [ProductServing] { selection.options(for: product) }

    private var isDish: Bool {
        product.recipeId != nil || product.id.hasPrefix("offline-recipe:") ||
            (product.recipeId == nil && product.isMine == nil && product.brand == "Домашнее блюдо")
    }

    private var ownsProduct: Bool { !isDish && product.isMine == true }

    private func openEditor() {
        guard features.products, !saving else { return }
        amountFocused = false
        var source = product
        source.serving = defaultServing
        source.servings = servingOptions
        if ownsProduct { editingProduct = source } else { copySource = source }
    }

    private func editRecipe() {
        guard features.recipes, !saving, let recipe, recipe.product.isMine == true else { return }
        amountFocused = false
        editingRecipe = recipe
    }

    @ViewBuilder private var composition: some View {
        if let recipe {
            RecipeContents(recipe: recipe, open: { line in
                amountFocused = false
                ingredient = line
            }, edit: editRecipe)
            .disabled(saving)
        } else if let recipeFailure {
            Button { retry += 1 } label: {
                Label(recipeFailure, fixedSymbol: "arrow.clockwise")
            }
        } else {
            ProgressView(L("Загружаем состав…"))
        }
    }

    private var contents: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if large {
                    // Keep the two actions pinned without letting the title displace the keyboard viewport.
                    Text(isDish ? L("Блюдо") : ownsProduct && features.products ? L("Продукт") : title)
                        .expFont(.title2, weight: .semibold)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 8) {
                        FoodProductTitle(product: product)
                        Spacer(minLength: 0)
                        if !isDish && features.products {
                            ExpIconButton(title: ownsProduct ? L("Редактировать продукт") : L("Редактировать копию продукта"),
                                          icon: "pencil", size: large ? ExpCalcStyle.minimumTapSize : ExpCalcStyle.dayControlSize,
                                          action: openEditor)
                            .accessibilityIdentifier(ownsProduct ? "product.editPencil" : "food.editCopy")
                            .disabled(saving)
                        }
                    }
                    FoodProductNutrients(product: product, serving: defaultServing)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(FoodSurface.field, in: .rect(cornerRadius: ExpCalcStyle.smallCardRadius))

                if showsMealPicker {
                    MealPicker(selection: $chosenMeal, initial: initialMeal)
                        .disabled(saving)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(selection.selectedServing == nil ? (onDelete == nil ? L("Граммовка") : L("Граммы")) : L("Количество"))
                        .expFont(.subheadline, weight: .medium).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    if let pendingPortion, selection.grams.isEmpty {
                        Text(pendingPortion.hint).expFont(.footnote).foregroundStyle(.secondary)
                    }
                    if !large, !servingOptions.isEmpty {
                        quickServingButtons
                    }
                    let layout = large && !servingOptions.isEmpty
                        ? AnyLayout(VStackLayout(alignment: .center, spacing: 8))
                        : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        TextField(selection.selectedServing == nil ? L("Граммы") : L("Количество"), text: $selection.grams, prompt: Text("0"))
                            .keyboardType(.decimalPad)
                            .focused($amountFocused)
                            .multilineTextAlignment(.center)
                            .expFont(.title2, weight: .semibold).monospacedDigit()
                            .frame(minWidth: 80, minHeight: large ? ExpCalcStyle.minimumTapSize : nil)
                            .accessibilityLabel(selection.selectedServing.map { L("Количество") + ", " + $0.unitLabel } ?? L("Граммы"))
                            .accessibilityIdentifier("foodAmount")
                        if servingOptions.isEmpty {
                            Text(L("г")).foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        } else {
                            servingPicker
                        }
                    }
                    .expInputSurface()
                }

                if let failure { Text(failure).expFont(.footnote).foregroundStyle(.red) }
                ExpPrimaryButton(title: saving ? L("Сохраняем…") : buttonTitle, action: save)
                .disabled(amount == nil || saving)
                .accessibilityIdentifier("saveFoodAmount")
                if let amount {
                    PortionNutritionPreview(
                        product: product,
                        visibleEntries: dayEntries.filter { !deletionUndo.isHidden(.meal($0.id)) },
                        pendingItems: diary.pending,
                        dayGoals: dayGoals,
                        amount: amount
                    )
                }
                if isDish { composition }
                if features.products && ownsProduct {
                    Button(action: openEditor) {
                        Label(L("Редактировать продукт"), fixedSymbol: "pencil")
                            .foodActionLabel(minHeight: 36)
                    }
                    .foodSecondaryAction()
                    .disabled(saving)
                    .accessibilityIdentifier("product.edit")
                }
                if let onDelete {
                    Button(role: .destructive) { confirmingDelete = true } label: {
                        Text(L("Удалить")).foodActionLabel(minHeight: 36)
                    }
                    .foodSecondaryAction()
                    .tint(.primary)
                    .disabled(saving)
                    .confirmationDialog(L("Удалить запись?"), isPresented: $confirmingDelete, titleVisibility: .visible) {
                        Button(L("Удалить"), role: .destructive) { submit(onDelete) }
                    }
                }
            }
            .padding(18)
        }
    }

    private var recipeAction: (() -> Void)? {
        guard features.recipes, recipe?.product.isMine == true else { return nil }
        return { editRecipe() }
    }

    private var productAction: (() -> Void)? {
        guard features.products, ownsProduct else { return nil }
        return { openEditor() }
    }

    private var page: some View {
        VStack(spacing: 8) {
            FoodPageHeader(title: large ? nil : title, dish: isDish, editDish: recipeAction, editProduct: productAction) {
                if let onBack {
                    FoodIconButton(title: backToDraft ? L("Назад") : L("Заменить"), icon: backToDraft ? "chevron.left" : "arrow.left.arrow.right") {
                        draftMeal = chosenMeal
                        draftGrams = selection.selectedServing == nil ? selection.grams : amount.map(formatServingNumber)
                        amountFocused = false
                        onBack()
                    }
                    .accessibilityIdentifier(backToDraft ? "newProduct.portionBack" : "food.changeProduct")
                    .disabled(saving)
                }
                FoodIconButton(title: L("Закрыть"), icon: "xmark", action: onClose)
                    .accessibilityIdentifier("food.close")
                    .disabled(saving)
            }
            contents
        }
        .background(FoodSurface.canvas.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(title)
        .toolbar(.hidden, for: .navigationBar)
        .submitLabel(.return)
        .onSubmit(save)
        .interactiveDismissDisabled(saving)
    }

    private var recipePage: some View {
        page
        .sheet(item: $editingRecipe) { current in
            RecipeEditorView(api: diary.api, day: diary.day, recipe: current) { updated in
                edited = updated.product
                recipe = updated
                editingRecipe = nil
            }
        }
        .sheet(item: $ingredient) { line in
            FoodAmountForm(product: line.product, title: L("Продукт"), buttonTitle: L("Добавить"),
                           initialGrams: line.grams, initialMeal: chosenMeal ?? initialMeal,
                           diary: diary, onClose: { ingredient = nil }) { item, grams, meal in
                if onDelete == nil {
                    try await onSubmit(item, grams, meal)
                } else {
                    try await diary.add(item, grams: grams, meal: meal)
                }
                ingredient = nil
            }
        }
        .task(id: product.id + ":" + String(retry)) {
            recipe = nil
            recipeFailure = nil
            guard isDish else { return }
            do {
                let detail = try await diary.api.recipeRepository.detail(for: product)
                guard !Task.isCancelled else { return }
                recipe = detail
                edited = detail.product
            } catch {
                if !Task.isCancelled { recipeFailure = L("Повторить загрузку состава") }
            }
        }
    }

    var body: some View {
        recipePage
        .sheet(item: $editingProduct) { source in
            ProductEditorView(api: diary.api, day: diary.day, editing: source) { updated in
                selection.resetServing()
                edited = updated
                editingProduct = nil
            }
            .presentationBackground(ExpCalcStyle.canvas)
        }
        .onReceive(NotificationCenter.default.publisher(for: .foodProductUpdated)) { event in
            guard event.object as? DiaryCache === diary.api.diary,
                  let value = event.userInfo?["product"] as? Product else { return }
            changedProducts[value.id] = value
            for index in dayEntries.indices where dayEntries[index].product.id == value.id {
                dayEntries[index].product = value
            }
        }
        .sheet(item: $copySource) { source in
            ProductEditorView(api: diary.api, day: diary.day, copyFrom: source) { created in
                if let onCopy { onCopy(created) } else { edited = created }
                copySource = nil
            }
            .presentationBackground(ExpCalcStyle.canvas)
        }
        .onChange(of: original.id) { edited = nil }
        .onChange(of: product.id) { selection.resetServing() }
        .onChange(of: selection.grams) { if !selection.grams.isEmpty { pendingPortion = nil } }
        .task(id: product.id) {
            guard let hydrated = await diary.details(for: product), !Task.isCancelled else { return }
            if let pendingPortion, selection.grams.isEmpty, selection.selectedServing == nil {
                let draft = pendingPortion.draft(for: hydrated)
                selection.grams = draft.input
                selection.selectedServing = draft.selected
                self.pendingPortion = draft.pending
            }
            selection.detailedServing = hydrated.defaultServing
            selection.detailedServings = hydrated.servings ?? []
        }
        .task {
#if os(iOS)
            if !voiceOver, onDelete == nil, UIDevice.current.userInterfaceIdiom == .phone {
                await Task.yield()
                if !Task.isCancelled { amountFocused = true }
            }
#endif
        }
        .task {
            guard diary.snapshot?.entries == nil || diary.snapshot?.goals == nil else { return }
            async let entries = diary.entries()
            async let goals = diary.goals()
            if let (result, targets) = try? await (entries, goals), !Task.isCancelled {
                dayEntries = result.filter { $0.id != diary.excludedEntryID }.map { row in
                    var entry = row
                    if let updated = changedProducts[row.product.id] { entry.product = updated }
                    return entry
                }
                dayGoals = targets
            }
        }
    }

    private var servingPicker: some View {
        Menu {
            Button {
                selection.applyServing(nil)
            } label: {
                if selection.selectedServing == nil { Label(L("Граммы"), fixedSymbol: "checkmark", size: 12) }
                else { Text(L("Граммы")) }
            }
            ForEach(servingOptions, id: \.self) { serving in
                Button {
                    selection.applyServing(serving)
                } label: {
                    if selection.selectedServing == serving { Label(serving.unitLabel, fixedSymbol: "checkmark", size: 12) }
                    else { Text(serving.unitLabel) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(large ? selection.selectedServing?.unitLabel ?? L("Граммы") : selection.selectedServing?.name ?? L("г"))
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                ExpSymbol("chevron.up.chevron.down", size: 11, weight: .semibold)
                    .accessibilityHidden(true)
            }
            .expFont(.subheadline, weight: .medium)
            .foregroundStyle(.primary)
            .padding(.horizontal, 4)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Единица порции"))
        .accessibilityValue(selection.selectedServing?.unitLabel ?? L("Граммы"))
        .accessibilityIdentifier("food.serving")
    }

    private var quickServingButtons: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                quickServingButton(nil)
                ForEach(servingOptions, id: \.self) { serving in
                    quickServingButton(serving)
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func quickServingButton(_ serving: ProductServing?) -> some View {
        let isSelected = selection.selectedServing == serving
        return Button {
            selection.applyServing(serving)
        } label: {
            Text(serving?.unitLabel ?? L("Граммы"))
                .expFont(.subheadline, weight: .medium)
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.glass)
        .tint(isSelected ? ExpCalcStyle.green : .primary)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func save() {
        guard let amount else { return }
        let meal = chosenMeal ?? initialMeal ?? MealType.inferred(at: .now)
        submit { try await onSubmit(product, amount, meal) }
    }

    private func submit(_ operation: @escaping () async throws -> Void) {
        guard !saving else { return }
        saving = true
        amountFocused = false
        failure = nil
        Task {
            defer { saving = false }
            do { try await operation() }
            catch { failure = ConnectionRegion.inlineMessage(for: error) }
        }
    }
}
