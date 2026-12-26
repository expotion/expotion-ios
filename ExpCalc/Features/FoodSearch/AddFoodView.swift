import ExpotionDesign
import SwiftUI

struct TrackerSearchContext {
    let close: () -> Void
    var opensMenu = false
}

struct FoodDiarySnapshot {
    let entries: [Entry]?
    let goals: Goals?
}

enum MealProductSearch: String {
    case voice, ingredient
}

struct AddFoodView: View {
    let api: APIClient
    let day: String
    let onSaved: () -> Void
    private let onProductSelected: ((Product, SearchPortion?) -> Void)?
    private let excludingProductID: String?
    private let productSearch: MealProductSearch?
    private var searchPrefix: String { productSearch?.rawValue ?? "food" }
    private let trackerSearch: TrackerSearchContext?
    private let diarySnapshot: FoodDiarySnapshot?
    @State private var editedProducts: [String: Product] = [:]
    private var currentSnapshot: FoodDiarySnapshot? {
        guard let diarySnapshot else { return nil }
        let rows = diarySnapshot.entries?.map { entry in
            var row = entry
            if let product = editedProducts[row.product.id] { row.product = product }
            return row
        }
        return FoodDiarySnapshot(entries: rows, goals: diarySnapshot.goals)
    }
    private let onScannerVisibility: (Bool) -> Void

    @Environment(AccountSettings.self) private var account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.featureAccess) private var features
    @Environment(\.expUsesLargeLayout) private var large
    @Environment(\.expWindowWidth) private var windowWidth
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @FocusState private var searching: Bool
    @State private var model: FoodSearchModel
    @State private var navigation: FoodSearchCoordinator
    @State private var selectedPortion: SearchPortion?
    @State private var scanner: FoodSearchScanner
    @State private var basket = MealBasket()
    @State private var meal: MealType
    @State private var finishError: String?
    private var collecting: Bool { trackerSearch != nil }
    private var source: DiaryProductSource {
        DiaryProductSource(api: api, recognizesBarcodes: features.barcode)
    }
    private var queryBarcode: String? { features.barcode ? BarcodeQuery.exactCode(term) : nil }
    private var term: String { model.term }

    init(
        api: APIClient,
        day: String,
        initialMeal: MealType? = nil,
        initialProduct: Product? = nil,
        opensScanner: Bool = false,
        productSearch: MealProductSearch? = nil,
        initialQuery: String = "",
        excludingProductID: String? = nil,
        onProductSelected: ((Product, SearchPortion?) -> Void)? = nil,
        trackerSearch: TrackerSearchContext? = nil,
        diarySnapshot: FoodDiarySnapshot? = nil,
        focusesSearchOnEntry: Bool = true,
        onScannerVisibility: @escaping (Bool) -> Void = { _ in },
        onSaved: @escaping () -> Void
    ) {
        self.productSearch = productSearch
        self.excludingProductID = excludingProductID
        self.api = api
        self.day = day
        self.onProductSelected = onProductSelected
        self.trackerSearch = trackerSearch
        _meal = State(initialValue: initialMeal ?? MealType.inferred(at: .now))
        self.diarySnapshot = diarySnapshot
        self.onSaved = onSaved
        self.onScannerVisibility = onScannerVisibility
        let entries = day == DiaryDay.key(.now) ? diarySnapshot?.entries : nil
        let search = FoodSearchModel(entries: entries ?? [])
        search.query = initialQuery
        _model = State(initialValue: search)
        _navigation = State(initialValue: FoodSearchCoordinator(
            initialProduct: initialProduct,
            focusOnEntry: focusesSearchOnEntry && initialProduct == nil && !opensScanner
        ))
        _scanner = State(initialValue: FoodSearchScanner(opensScanner: opensScanner))
    }

    var body: some View {
        @Bindable var navigation = navigation
        return NavigationStack(path: $navigation.path) {
            searchPage
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: FoodSelection.self) { item in
                    portion(item.product, onBack: {
                        navigation.back(animated: !collecting)
                    }, onClose: {
                        if collecting { returnToSearch() } else { close() }
                    })
                }
                .onReceive(NotificationCenter.default.publisher(for: .connectionRestored)) { _ in
                    model.retry += 1
                }
                .onReceive(NotificationCenter.default.publisher(for: .offlineSyncFinished)) { _ in
                    model.retry += 1
                }
                .task(id: model.retry) { await model.loadRecent(from: source) }
                .task(id: SearchRequest(query: term, retry: model.retry, onlyMine: model.onlyMine, barcode: features.barcode)) { await model.search(term, in: source) }
                .onChange(of: model.onlyMine) { _, _ in
                    navigation.quickID = nil
                    navigation.resultScroll.scrollTo(edge: .top)
                }
                .onChange(of: model.input.portion) { _, _ in
                    navigation.draftGrams = nil
                    navigation.quickID = nil
                }
                .onChange(of: term) { _, _ in
                    navigation.hasScrolledSearch = false
                    navigation.quickID = nil
                }
                .onChange(of: meal) { _, _ in navigation.draftMeal = nil }
                .onChange(of: searching) { _, active in
                    if active { navigation.quickID = nil } else { navigation.editedSearch = false }
                }
                .sheet(isPresented: Binding(
                    get: { navigation.sheet != nil },
                    set: { if !$0 { navigation.sheet = nil } }
                ), onDismiss: applySheetResult) {
                    sheetContent
                }
        }
        .onReceive(NotificationCenter.default.publisher(for: .foodProductUpdated)) { notification in
            guard notification.object as? DiaryCache === api.diary,
                  let product = notification.userInfo?["product"] as? Product else { return }
            editedProducts[product.id] = product
            model.replaceProduct(product)
            basket.replaceProduct(product)
        }
        .disabled(basket.saving)
        .alert(L("Не удалось сохранить приём"), isPresented: Binding(
            get: { finishError != nil }, set: { if !$0 { finishError = nil } }
        )) { Button("OK") {} } message: { Text(finishError ?? "") }
        .opacity(scanner.showsEntryCamera ? 0 : 1)
        .accessibilityHidden(scanner.showsCamera || scanner.showsManualBarcode)
        .allowsHitTesting(!scanner.showsCamera && !scanner.showsManualBarcode)
        .overlay {
            if features.barcode && scanner.showsManualBarcode {
                BarcodeLookupPage(
                    api: api, onBack: scanner.showCamera,
                    onSelect: { product in
                        scanner.completed()
                        choose(product, fromSearch: false)
                    },
                    onMissing: { presentBarcodeEditor($0) },
                    onScan: scanner.showCamera
                )
                .background(ExpCalcStyle.canvas.ignoresSafeArea())
            }
        }
        .overlay {
            if features.barcode && scanner.showsCamera {
                BarcodeCameraOverlay(
                    onCode: { resolve($0, fromCamera: true, label: $1) },
                    onNutrition: { presentBarcodeEditor(BarcodeQuery.exactCode(term) ?? "", label: $0) },
                    onName: { name in
                        scanner.completed()
                        model.query = name
                        searching = true
                    },
                    onBack: { scanner.dismiss(closeSearch: close) },
                    onManual: scanner.showManualInput,
                    resolving: scanner.resolving
                )
            } else if scanner.resolving, navigation.sheet == nil {
                BarcodeLoadingIndicator()
            }
        }
        .animation(.easeInOut(duration: FoodSearchLayout.cameraTransition), value: scanner.showsCamera)
        .onChange(of: scanner.showsEntryCamera, initial: true) { _, visible in onScannerVisibility(visible) }
        .onChange(of: features.barcode, initial: true) { _, enabled in
            if !enabled && (scanner.showsCamera || scanner.showsManualBarcode) {
                scanner.cancel()
                scanner.completed()
                searching = true
            }
        }
        .onChange(of: features.voice) { _, enabled in
            if !enabled && navigation.sheet == .voice { navigation.sheet = nil }
        }
        .onChange(of: features.advancedSearch) { _, enabled in
            if !enabled {
                navigation.quickID = nil
                model.onlyMine = false
            }
        }
        .onDisappear { scanner.cancel() }
        .alert(L("Не удалось открыть продукт"), isPresented: navigation.sheet == nil ? actionErrorPresented : .constant(false)) {
            Button("OK", role: .cancel) { scanner.errorMessage = nil }
        } message: {
            Text(scanner.errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var sheetContent: some View {
        switch navigation.sheet {
        case let .editor(name, barcode, label):
            if onProductSelected != nil || collecting {
                ProductEditorView(
                    api: api, day: day, name: name, barcode: barcode, label: label,
                    onExistingSelected: { product in
                        navigation.dismissSheet(then: .select(product))
                    }
                ) { product in
                    navigation.dismissSheet(then: .select(product))
                }
            } else {
                ProductCreationSheet(api: api, day: day, name: name, barcode: barcode, label: label, onPortionSaved: {
                    onSaved()
                    close()
                }) { product in
                    editorPortion(product)
                }
            }
        case .basket:
            MealBasketView(basket: basket, meal: meal)
                .presentationBackground(ExpCalcStyle.canvas)
        case .recipe:
            RecipeEditorView(api: api, day: day, initialName: productSearch == .voice ? term : "") { product in
                navigation.dismissSheet(then: .select(product))
            }
        case .voice:
            VoiceMealEditorView(api: api, day: day, initialMeal: meal, onSaved: {}, pendingItems: basket.items, onCollect: { items in
                guard navigation.sheet == .voice, !basket.saving else { return }
                basket.onTrainingExample = account.enqueueTraining
                for item in items { basket.add(item) }
                navigation.dismissSheet(then: .finishMeal)
            })
        case .weight:
            WeightEditorView(api: api, day: DiaryDay.date(day) ?? .now) {
                navigation.sheet = nil
                onSaved()
            }
            .presentationDetents(large ? [.large] : [.height(FoodSearchLayout.weightEditorHeight(expert: features.expert)), .large])
        case nil:
            EmptyView()
        }
    }

    private var actionErrorPresented: Binding<Bool> {
        Binding(get: { scanner.errorMessage != nil }, set: { if !$0 { scanner.errorMessage = nil } })
    }

    private func editorPortion(_ product: Product) -> some View {
        NavigationStack {
            portion(product, onBack: { navigation.sheet = nil }, onClose: {
                navigation.dismissSheet(then: .close)
            })
        }
    }

    private func portion(
        _ product: Product,
        onBack: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) -> some View {
        @Bindable var navigation = navigation
        let diary = PortionDiary(api: api, day: day, snapshot: currentSnapshot, pending: basket.items)
        return FoodAmountForm(
            product: product,
            title: L("Порция"),
            buttonTitle: collecting ? L("Добавить") : L("Добавить в дневник"),
            searchPortion: selectedPortion,
            initialMeal: collecting ? meal : nil,
            diary: diary,
            onBack: onBack,
            onClose: onClose,
            draftGrams: $navigation.draftGrams, draftMeal: $navigation.draftMeal
        ) { product, grams, meal in
            if collecting {
                self.meal = meal
                basket.add(product, grams: grams)
                returnToSearch()
                return
            }
            try await diary.add(product, grams: grams, meal: meal)
            onSaved()
            onClose()
        }
    }

    private var searchPage: some View {
        VStack(spacing: 8) {
            if !large { searchHeader }
            FoodSearchResults(
                api: api,
                model: model,
                navigation: navigation,
                searching: $searching,
                collecting: collecting,
                excludingProductID: excludingProductID,
                resolving: scanner.resolving,
                choose: { choose($0) },
                onQuickAdd: { product, grams in
                    basket.add(product, grams: grams)
                    returnToSearch()
                }
            ) {
                if large { searchHeader }
            }
            .scrollBounceBehavior(.always)
            .contentMargins(.bottom, 12, for: .scrollContent)
        }
        .frame(maxWidth: FoodSearchLayout.maximumWidth)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            TrackerComposer(
                identifierPrefix: searchPrefix,
                fadesAtKeyboard: searching,
                showsQuickActions: trackerSearch != nil,
                createProduct: productSearch != nil && features.products ? { perform(.product) } : nil,
                opensMenuOnEntry: trackerSearch?.opensMenu == true,
                select: selectSearchAction
            ) {
                searchField.padding(.vertical, 8)
            }
            .disabled(scanner.resolving)
        }
        .frame(maxWidth: .infinity)
        .background(ExpCalcStyle.canvas.ignoresSafeArea())
        .task {
            guard navigation.focusOnEntry else { return }
            navigation.focusOnEntry = false
            guard !voiceOver else { return }
            await Task.yield()
            searching = true
        }
    }

    private var searchHeader: some View {
        VStack(spacing: 8) {
            if productSearch != nil {
                FoodPageHeader(title: L("Поиск продуктов")) {
                    FoodIconButton(title: L("Закрыть"), icon: "xmark", action: close)
                        .accessibilityIdentifier("\(searchPrefix).close")
                }
                .padding(.top, 8)
                if features.products || (productSearch == .voice && features.recipes) {
                    let layout = large ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                    layout { creationActions }
                        .padding(.horizontal, 18)
                        .disabled(scanner.resolving)
                }
            } else if collecting {
                MealSearchHeader(count: basket.items.count, calories: basket.calorieTotal, meal: $meal, saving: basket.saving,
                                 showActions: !searching || !navigation.editedSearch || term.isEmpty, review: {
                    searching = false
                    navigation.quickID = nil
                    navigation.sheet = .basket
                }, finish: finishMeal, perform: perform)
                let layout = large
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                    : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Text(term.isEmpty ? (model.onlyMine ? L("Мои продукты и блюда") : L("История продуктов")) : L("Поиск"))
                        .expFont(.caption, weight: .medium)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("food.resultsHeading")
                    if !large { Spacer(minLength: 0) }
                    if features.advancedSearch {
                        if large {
                            Menu {
                                authorPicker
                            } label: {
                                HStack {
                                    Text(model.onlyMine ? L("Мои") : L("Все"))
                                        .expFont(.subheadline, weight: .medium)
                                        .fixedSize(horizontal: false, vertical: true)
                                    ExpSymbol("chevron.up.chevron.down", size: 14, weight: .semibold)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .frame(minHeight: 44)
                                .contentShape(Capsule())
                            }
                            .tint(.primary)
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .accessibilityLabel(L("Автор"))
                            .accessibilityValue(model.onlyMine ? L("Мои") : L("Все"))
                            .accessibilityIdentifier("food.onlyMine")
                        } else {
                            authorPicker
                                .labelsHidden()
                                .pickerStyle(.segmented)
                                .controlSize(.mini)
                                .frame(width: 126)
                                .accessibilityIdentifier("food.onlyMine")
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.bottom, 3)
            } else {
                FoodPageHeader(title: !large && navigation.hasScrolledSearch ? nil : L("Поиск продуктов")) {
                    if features.products {
                        FoodIconButton(title: L("Новый продукт"), icon: "plus") {
                            searching = false
                            selectedPortion = model.input.portion
                            let code = queryBarcode
                            navigation.sheet = .editor(name: code == nil ? term : "", barcode: code ?? "")
                        }
                        .accessibilityIdentifier("food.newProduct")
                        .disabled(scanner.resolving)
                    }
                    FoodIconButton(title: L("Закрыть"), icon: "xmark", action: close)
                        .accessibilityIdentifier("food.close")
                }
            }
        }
    }

    private var authorPicker: some View {
        @Bindable var model = model
        return Picker(L("Автор"), selection: $model.onlyMine) {
            Text(L("Все")).tag(false)
            Text(L("Мои")).tag(true)
        }
    }

    @ViewBuilder
    private var creationActions: some View {
        if features.products {
            creationButton(L("Создать продукт"), action: .product)
                .accessibilityIdentifier("\(searchPrefix).createProduct")
        }
        if productSearch == .voice && features.recipes {
            creationButton(L("Создать блюдо"), action: .recipe)
                .accessibilityIdentifier("voice.createRecipe")
        }
    }

    private func creationButton(_ title: String, action: MealSearchAction) -> some View {
        Button { perform(action) } label: {
            HStack(spacing: 6) {
                ExpSymbol(action.symbol, size: 17, weight: .medium)
                Text(title)
                    .expFont(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, large ? 14 : 6)
            .padding(.vertical, large ? 10 : 4)
            .frame(maxWidth: .infinity, minHeight: ExpCalcStyle.minimumTapSize)
            .contentShape(.rect(cornerRadius: ExpCalcStyle.mediumCardRadius))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: large ? ExpCalcStyle.mediumCardRadius : 22))
        .accessibilityLabel(title)
    }

    private func perform(_ action: MealSearchAction) {
        navigation.quickID = nil
        searching = action == .search
        switch action {
        case .search: break
        case .camera, .barcode: openScanner()
        case .voice: if features.voice { navigation.sheet = .voice }
        case .product:
            guard features.products else { return }
            selectedPortion = model.input.portion
            let code = queryBarcode
            navigation.sheet = .editor(name: code == nil ? term : "", barcode: code ?? "")
        case .recipe:
            selectedPortion = model.input.portion
            if features.recipes { navigation.sheet = .recipe }
        }
    }

    private func returnToSearch() {
        selectedPortion = nil
        model.query = ""
        navigation.returnToSearch()
        Task { @MainActor in
            await Task.yield()
            if !voiceOver && navigation.sheet == nil && navigation.path.isEmpty { searching = true }
        }
    }

    private func finishMeal() {
        guard !basket.saving else { return }
        guard !basket.items.isEmpty else { close(); return }
        searching = false
        let count = basket.items.count
        Task {
            do {
                try await basket.save(api: api, day: day, meal: meal)
                onSaved()
                close()
            } catch {
                if count != basket.items.count { onSaved() }
                guard let message = ConnectionRegion.inlineMessage(for: error) else { return }
                finishError = L("Осталось сохранить: %lld. %@", basket.items.count, message)
            }
        }
    }

    private func selectSearchAction(_ action: TrackerQuickAction) {
        if collecting {
            switch action {
            case .voice: perform(.voice)
            case .barcode: perform(.barcode)
            case .weight:
                guard features.weight else { return }
                navigation.quickID = nil
                searching = false
                navigation.sheet = .weight
            case .recipe: perform(.recipe)
            case .product: perform(.product)
            }
        } else if case .barcode = action {
            openScanner()
        }
    }

    private var searchField: some View {
        TextField(large || windowWidth <= 375 ? L("Поиск") : L("Поиск продукта"), text: Binding(
            get: { model.query },
            set: { value in
                if value != model.query { navigation.editedSearch = true }
                model.query = value
            }
        ))
            .expFont(.body)
            .submitLabel(.search)
            .focused($searching)
            .accessibilityLabel(L("Поиск продукта"))
            .accessibilityIdentifier(productSearch != nil ? "\(searchPrefix).foodSearch" : "foodSearch")
    }

    private func openScanner() {
        guard features.barcode else { return }
        navigation.quickID = nil
        searching = false
        selectedPortion = nil
        scanner.showCamera()
    }

    private func presentBarcodeEditor(_ barcode: String, label: LabelNutrition = LabelNutrition()) {
        scanner.completed()
        searching = false
        guard features.products else {
            scanner.errorMessage = L("Продукт не найден. Попробуйте поиск по названию.")
            return
        }
        navigation.sheet = .editor(name: BarcodeQuery.exactCode(term) == nil ? term : "", barcode: barcode, label: label)
    }

    private func close() {
        scanner.cancel()
        searching = false
        if let trackerSearch {
            trackerSearch.close()
        } else {
            dismiss()
        }
    }

    private func choose(_ product: Product, fromSearch: Bool = true) {
        selectedPortion = fromSearch ? model.input.portion : nil
        navigation.rememberSelection()
        if product.catalog == true || product.id.hasPrefix("catalog:") {
            guard let barcode = product.barcode else {
                scanner.errorMessage = MealEntryError.missingProduct.localizedDescription
                return
            }
            searching = false
            resolve(barcode)
        } else {
            select(product)
        }
    }

    private func select(_ product: Product) {
        guard product.id != excludingProductID else {
            scanner.errorMessage = L("Блюдо нельзя добавить в собственный состав.")
            return
        }
        if let onProductSelected {
            onProductSelected(product, selectedPortion)
            close()
        } else {
            navigation.present(product, animated: !collecting) { searching = false }
        }
    }

    private func resolve(_ barcode: String, fromCamera: Bool = false, label: LabelNutrition = LabelNutrition()) {
        scanner.resolve(
            barcode,
            fromCamera: fromCamera,
            using: source.resolveBarcode,
            onMatch: select,
            onMissing: { presentBarcodeEditor(barcode, label: label) }
        )
    }

    private func applySheetResult() {
        switch navigation.takeSheetResult() {
        case .close: close()
        case .finishMeal: finishMeal()
        case .select(let product):
            if model.onlyMine { model.retry += 1 }
            select(product)
        case nil: break
        }
    }
}

private struct SearchRequest: Hashable {
    let query: String
    let retry: Int
    let onlyMine: Bool
    let barcode: Bool
}

private enum FoodSearchLayout {
    static let maximumWidth: CGFloat = 680
    static let cameraTransition: TimeInterval = 0.25

    static func weightEditorHeight(expert: Bool) -> CGFloat { expert ? 410 : 330 }
}
