import SwiftUI
#if os(iOS)
import UIKit
#endif

struct TrackerSearchContext {
    let collectsMeal: Bool
    let select: (TrackerQuickAction) -> Void
    let close: () -> Void
    var opensMenu = false
}

struct FoodDiarySnapshot {
    let entries: [Entry]?
    let goals: Goals?
}

struct AddFoodView: View {
    @Environment(RecordDeletionUndo.self) private var deletionUndo
    let api: APIClient
    let day: String
    let onSaved: () -> Void
    private let onProductSelected: ((Product) -> Void)?
    private let trackerSearch: TrackerSearchContext?
    private let diarySnapshot: FoodDiarySnapshot?
    private let onScannerVisibility: (Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("expcalc.proMode") private var isProMode = false
    @FocusState private var searching: Bool
    @State private var query = ""
    @State private var recentEntries: [Entry] = []
    @State private var catalog: [Product] = []
    @State private var catalogQuery: String?
    @State private var catalogRefreshing = false
    @State private var history: [Product] = []
    @State private var recentLoading = true
    @State private var path: [FoodSelection]
    @State private var sheet: FoodSheet?
    @State private var pendingProduct: Product?
    @State private var showsCamera: Bool
    @State private var showsManualBarcode = false
    @State private var lookupTask: Task<Void, Never>?
    @State private var closesSearchAfterSheet = false
    @State private var resolving = false
    @State private var actionError: String?
    @State private var retry = 0
    @State private var basket = MealBasket()
    @State private var meal: MealType
    @State private var quickID: String?
    @State private var finishError: String?
    private var collecting: Bool { trackerSearch?.collectsMeal == true }
    @State private var draftGrams: String?
    @State private var draftMeal: MealType?
    @State private var resultScroll = ScrollPosition()
    @State private var resultOffset: CGFloat = 0
    @State private var selectedResultOffset: CGFloat?
    @State private var offsetToRestore: CGFloat?
    @State private var hasScrolledSearch = false
    @State private var editedSearch = false
    @State private var focusOnEntry: Bool
    @State private var scansOnEntry: Bool

    init(
        api: APIClient,
        day: String,
        initialProduct: Product? = nil,
        opensScanner: Bool = false,
        onProductSelected: ((Product) -> Void)? = nil,
        trackerSearch: TrackerSearchContext? = nil,
        diarySnapshot: FoodDiarySnapshot? = nil,
        focusesSearchOnEntry: Bool = true,
        onScannerVisibility: @escaping (Bool) -> Void = { _ in },
        onSaved: @escaping () -> Void
    ) {
        self.api = api
        self.day = day
        self.onProductSelected = onProductSelected
        self.trackerSearch = trackerSearch
        _meal = State(initialValue: api.selectedMeal ?? MealType.inferred(at: .now))
        self.diarySnapshot = diarySnapshot
        self.onSaved = onSaved
        self.onScannerVisibility = onScannerVisibility
        if day == DiaryDay.key(.now), let entries = diarySnapshot?.entries {
            _recentEntries = State(initialValue: entries)
        }
        _path = State(initialValue: initialProduct.map { [FoodSelection(product: $0)] } ?? [])
        _focusOnEntry = State(initialValue: focusesSearchOnEntry && initialProduct == nil && !opensScanner)
        _scansOnEntry = State(initialValue: opensScanner)
        _showsCamera = State(initialValue: opensScanner)
    }

    private var term: String { query.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    private var results: [Product] {
        let recent = Self.uniqueProducts(in: recentEntries.filter { !deletionUndo.isHidden(.meal($0.id)) })
        guard !term.isEmpty else {
            if recent.isEmpty { return history }
            let ids = Set(recent.map(\.id))
            return recent + history.filter { !ids.contains($0.id) }
        }
        let matchingCatalog = catalogQuery == term ? catalog : []
        if BarcodeQuery.exactCode(term) != nil { return matchingCatalog }
        let catalogByID = Dictionary(matchingCatalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return mergeProductSearch(recent: recent, catalog: matchingCatalog, query: term).map { product in
            guard let match = catalogByID[product.id], match.serving != nil || match.servings != nil else { return product }
            var enriched = product
            enriched.serving = match.serving ?? product.serving
            enriched.servings = match.servings ?? product.servings
            return enriched
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            searchPage
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: FoodSelection.self) { item in
                    portion(item.product, onBack: {
                        guard !path.isEmpty else { return }
                        offsetToRestore = selectedResultOffset ?? resultOffset
                        if trackerSearch != nil {
                            withoutNavigationAnimation { path.removeLast() }
                        } else {
                            path.removeLast()
                        }
                    }, onClose: {
                        if collecting { returnToSearch() } else { close() }
                    })
                }
                .onReceive(NotificationCenter.default.publisher(for: .connectionRestored)) { _ in
                    retry += 1
                }
                .onReceive(NotificationCenter.default.publisher(for: .offlineSyncFinished)) { _ in
                    retry += 1
                }
                .task(id: retry) { await loadRecent() }
                .task(id: SearchRequest(query: term, retry: retry)) { await search(term) }
                .onChange(of: term) { _, _ in
                    hasScrolledSearch = false
                    quickID = nil
                }
                .onChange(of: meal) { _, _ in draftMeal = nil }
                .onChange(of: searching) { _, active in
                    if active { quickID = nil } else { editedSearch = false }
                }
                .sheet(isPresented: Binding(
                    get: { sheet != nil },
                    set: { if !$0 { sheet = nil } }
                ), onDismiss: applySheetResult) {
                    switch sheet {
                    case let .editor(name, barcode, label):
                        if onProductSelected != nil || collecting {
                            ProductEditorView(
                                api: api, day: day, name: name, barcode: barcode, label: label,
                                onExistingSelected: { product in
                                    pendingProduct = product
                                    sheet = nil
                                }
                            ) { product in
                                pendingProduct = product
                                sheet = nil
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
                        RecipeEditorView(api: api) { product in
                            pendingProduct = product
                            sheet = nil
                        }
                    case let .voice(recordImmediately):
                        VoiceMealEditorView(api: api, day: day, onSaved: {}, recordImmediately: recordImmediately, onCollect: { items in
                            for (product, grams) in items { basket.add(product, grams: grams) }
                            sheet = nil
                            returnToSearch()
                        })
                    case .weight:
                        WeightEditorView(api: api, day: DiaryDay.date(day) ?? .now) {
                            sheet = nil
                            onSaved()
                        }
                        .presentationDetents([.height(isProMode ? 410 : 330), .large])
                    case nil:
                        EmptyView()
                    }
                }
        }
        .disabled(basket.saving)
        .alert("Не удалось сохранить приём", isPresented: Binding(
            get: { finishError != nil }, set: { if !$0 { finishError = nil } }
        )) { Button("OK") {} } message: { Text(finishError ?? "") }
        .opacity(showsEntryCamera ? 0 : 1)
        .accessibilityHidden(showsCamera || showsManualBarcode)
        .allowsHitTesting(!showsCamera && !showsManualBarcode)
        .overlay {
            if showsManualBarcode {
                BarcodeLookupPage(
                    api: api, onBack: reopenCamera,
                    onSelect: { product in
                        showsManualBarcode = false
                        scansOnEntry = false
                        choose(product)
                    },
                    onMissing: { presentBarcodeEditor($0) },
                    onScan: reopenCamera
                )
                .background(ExpCalcStyle.canvas.ignoresSafeArea())
            }
        }
        .overlay {
            if showsCamera {
                BarcodeCameraOverlay(
                    onCode: { resolve($0, fromCamera: true, label: $1) },
                    onNutrition: { presentBarcodeEditor(BarcodeQuery.exactCode(term) ?? "", label: $0) },
                    onName: { name in
                        scansOnEntry = false
                        showsCamera = false
                        query = name
                        searching = true
                    },
                    onBack: dismissScanner,
                    onManual: {
                        cancelBarcodeLookup()
                        showsCamera = false
                        showsManualBarcode = true
                    },
                    resolving: resolving
                )
            } else if resolving, sheet == nil {
                BarcodeLoadingIndicator()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: showsCamera)
        .onChange(of: showsEntryCamera, initial: true) { _, visible in onScannerVisibility(visible) }
        .onDisappear { cancelBarcodeLookup() }
        .alert("Не удалось открыть продукт", isPresented: sheet == nil ? actionErrorPresented : .constant(false)) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
    }

    private var showsEntryCamera: Bool { scansOnEntry && showsCamera }

    private var actionErrorPresented: Binding<Bool> {
        Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })
    }

    private func editorPortion(_ product: Product) -> some View {
        NavigationStack {
            portion(product, onBack: { sheet = nil }, onClose: {
                closesSearchAfterSheet = true
                sheet = nil
            })
        }
    }

    private func portion(
        _ product: Product,
        onBack: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) -> some View {
        FoodAmountForm(
            product: product,
            title: "Порция",
            buttonTitle: collecting ? "Добавить" : "Добавить в дневник",
            initialMeal: collecting ? meal : nil,
            diary: PortionDiary(api: api, day: day, snapshot: diarySnapshot, pending: basket.items),
            onBack: onBack,
            onClose: onClose,
            draftGrams: $draftGrams, draftMeal: $draftMeal
        ) { product, grams, meal in
            if collecting {
                self.meal = meal
                basket.add(product, grams: grams)
                returnToSearch()
                return
            }
            _ = try await api.forMeal(meal).addEntry(productID: product.id, grams: grams, date: day)
            onSaved()
            onClose()
        }
    }

    private var searchPage: some View {
        VStack(spacing: 8) {
            if collecting {
                MealSearchHeader(count: basket.items.count, meal: $meal, saving: basket.saving,
                                 showActions: !searching || !editedSearch || term.isEmpty, review: {
                    searching = false
                    quickID = nil
                    sheet = .basket
                }, finish: finishMeal, perform: perform)
            } else {
                FoodPageHeader(title: hasScrolledSearch ? nil : "Поиск продуктов") {
                    FoodIconButton(title: "Новый продукт", icon: "plus") {
                        searching = false
                        let code = BarcodeQuery.exactCode(term)
                        sheet = .editor(name: code == nil ? term : "", barcode: code ?? "")
                    }
                    .accessibilityIdentifier("food.newProduct")
                    .disabled(resolving)
                    FoodIconButton(title: "Закрыть", icon: "xmark", action: close)
                        .accessibilityIdentifier("food.close")
                }
            }
            resultsList
                .scrollBounceBehavior(.always)
                .contentMargins(.bottom, ExpCalcStyle.composerScrollInset, for: .scrollContent)
        }
            .frame(maxWidth: 680)
            .overlay(alignment: .bottom) {
                TrackerComposer(
                    identifierPrefix: "food",
                    fadesAtKeyboard: searching,
                    showsQuickActions: trackerSearch != nil,
                    opensMenuOnEntry: trackerSearch?.opensMenu == true,
                    select: selectSearchAction
                ) {
                    searchField.padding(.vertical, 8)
                }
                .disabled(resolving)
            }
            .frame(maxWidth: .infinity)
            .background(ExpCalcStyle.canvas.ignoresSafeArea())
            .task {
                guard focusOnEntry else { return }
                focusOnEntry = false
                await Task.yield()
                searching = true
            }
    }

    private func perform(_ action: MealSearchAction) {
        quickID = nil
        searching = action == .search
        switch action {
        case .search: break
        case .camera, .barcode: openScanner()
        case .voice: sheet = .voice(recordImmediately: false)
        case .product:
            let code = BarcodeQuery.exactCode(term)
            sheet = .editor(name: code == nil ? term : "", barcode: code ?? "")
        case .recipe: sheet = .recipe
        }
    }

    private func returnToSearch() {
        quickID = nil
        draftGrams = nil
        draftMeal = nil
        query = ""
        withoutNavigationAnimation { path.removeAll() }
        resultScroll.scrollTo(edge: .top)
        Task { @MainActor in
            await Task.yield()
            if sheet == nil && path.isEmpty { searching = true }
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
                finishError = "Осталось сохранить: \(basket.items.count). \(message)"
            }
        }
    }

    private func selectSearchAction(_ action: TrackerQuickAction) {
        if collecting {
            switch action {
            case .voice:
                quickID = nil
                searching = false
                sheet = .voice(recordImmediately: true)
            case .barcode: perform(.barcode)
            case .weight:
                quickID = nil
                searching = false
                sheet = .weight
            case .recipe: perform(.recipe)
            case .product: perform(.product)
            }
        } else if case .barcode = action {
            openScanner()
        } else {
            searching = false
            trackerSearch?.select(action)
        }
    }

    private var searchField: some View {
        TextField("Поиск продукта", text: Binding(
            get: { query },
            set: { value in
                if value != query { editedSearch = true }
                query = value
            }
        ))
            .expFont(.body)
            .submitLabel(.search)
            .focused($searching)
            .accessibilityIdentifier("foodSearch")
    }

    private var resultsList: some View {
        ScrollView {
            searchContent.padding(.horizontal, 18)
        }
        .scrollPosition($resultScroll)
        .onScrollPhaseChange { _, phase in
            if phase == .interacting {
                hasScrolledSearch = true
            }
        }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            max(0, geometry.contentOffset.y + geometry.contentInsets.top)
        } action: { _, offset in
            if path.isEmpty, offsetToRestore == nil { resultOffset = offset }
        }
        .onAppear {
            if let offsetToRestore {
                resultScroll.scrollTo(y: offsetToRestore)
                self.offsetToRestore = nil
            }
        }
        .scrollDismissesKeyboard(collecting && searching ? .immediately : .interactively)
    }

    private func openScanner() {
        quickID = nil
        searching = false
        showsCamera = true
    }

    private func reopenCamera() {
        showsManualBarcode = false
        showsCamera = true
    }

    private func dismissScanner() {
        cancelBarcodeLookup()
        if scansOnEntry { close() }
        else { showsCamera = false }
    }

    private func presentBarcodeEditor(_ barcode: String, label: LabelNutrition = LabelNutrition()) {
        showsCamera = false
        showsManualBarcode = false
        scansOnEntry = false
        searching = false
        sheet = .editor(name: BarcodeQuery.exactCode(term) == nil ? term : "", barcode: barcode, label: label)
    }

    private func close() {
        cancelBarcodeLookup()
        searching = false
        if let trackerSearch {
            trackerSearch.close()
        } else {
            dismiss()
        }
    }

    private var searchContent: some View {
        let products = results
        return LazyVStack(alignment: .leading, spacing: ExpCalcStyle.productCardSpacing) {
            if !products.isEmpty {
                if term.isEmpty {
                    Text("История продуктов")
                        .expFont(.caption, weight: .medium).foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                }
                ForEach(products, id: \.id) { product in
                    resultCard(product)
                }
            } else if (term.isEmpty && recentLoading) || (!term.isEmpty && (catalogRefreshing || catalogQuery != term)) {
                ProgressView(term.isEmpty ? "Загружаем историю" : "Ищем продукты")
                    .frame(maxWidth: .infinity).padding(.vertical, 45)
            } else {
                Text(term.isEmpty ? "В истории пока нет продуктов" : "По запросу «\(term)» ничего нет")
                    .expFont(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).multilineTextAlignment(.center)
                    .padding(.vertical, 45)
            }

        }
        .padding(.bottom, 12)
        .disabled(resolving)
    }

    private func resultCard(_ product: Product) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    quickID = nil
                    choose(product)
                } label: {
                    ProductNutritionRow(product: product)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("food.result.\(product.id)")
                if collecting {
                    Button {
                        searching = false
                        quickID = quickID == product.id ? nil : product.id
                    } label: {
                        Image(systemName: quickID == product.id ? "minus.circle" : "plus.circle")
                            .font(.system(size: 32, weight: .light))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ExpCalcStyle.green)
                    .accessibilityLabel(quickID == product.id ? "Свернуть" : "Добавить \(product.name)")
                    .accessibilityIdentifier("food.quick.\(product.id)")
                }
            }
            if quickID == product.id {
                Divider()
                QuickPortion(product: product, api: api) { grams in
                    basket.add(product, grams: grams)
                    returnToSearch()
                }
                .id(product.id)
            }
        }
        .padding(13)
        .background(FoodSurface.field, in: .rect(cornerRadius: ExpCalcStyle.smallCardRadius))
    }

    private func loadRecent() async {
        defer { if !Task.isCancelled { recentLoading = false } }
        let today = DiaryDay.key(.now)
        let cache = LocalCatalog.shared
        let saved = await cache.search("", api: api)
        let pending = await OfflineStore.shared.products(api: api)
        guard !Task.isCancelled else { return }
        var seen = Set<String>()
        history = (pending.reversed() + saved).filter { seen.insert($0.id).inserted }
        if history.isEmpty {
            let recent = await api.diary.recentEntries(from: "0001-01-01", through: today)
            if !Task.isCancelled { recentEntries = recent }
        }
        let start = await cache.historyStart(api: api, through: today)
        guard !Task.isCancelled, !(await OfflineStore.shared.isOffline(api: api)) else { return }
        do {
            // The first successful range request seeds the full index. An inclusive
            // cursor keeps same-day meals up to date without reloading years of data.
            let rows = try await api.entries(from: start, to: today)
            try Task.checkCancellation()
            await cache.storeEntries(rows, api: api, syncedThrough: today)
            let refreshed = await cache.search("", api: api)
            let unsynced = await OfflineStore.shared.products(api: api)
            guard !Task.isCancelled else { return }
            seen.removeAll()
            recentEntries = []
            history = (unsynced.reversed() + refreshed).filter { seen.insert($0.id).inserted }
        } catch {
            // ConnectionPresenter owns network errors. Keep the existing index visible.
        }
    }

    private static func uniqueProducts(in entries: [Entry]) -> [Product] {
        var seen = Set<String>()
        return entries.compactMap { entry in
            seen.insert(entry.product.id).inserted ? entry.product : nil
        }
    }

    private func search(_ query: String) async {
        guard !Task.isCancelled, query == term else { return }
        let cache = ProductSearchCache.shared
        let owner = api.userID.map { "\(api.cacheEnvironment):\($0)" }
        let preview = cache.preview(query, userID: owner)
        catalog = preview
        catalogQuery = query
        catalogRefreshing = !query.isEmpty
        guard !query.isEmpty else { return }

        let code = BarcodeQuery.exactCode(query)
        let saved = await LocalCatalog.shared.search(query, api: api)
        let pending = await OfflineStore.shared.products(api: api)
        guard !Task.isCancelled, query == term else { return }
        if let code {
            catalog = pending.first { $0.barcode == code }.map { [$0] } ?? saved
        } else {
            catalog = mergeProductSearch(recent: pending + saved, catalog: preview, query: query)
        }
        defer {
            if !Task.isCancelled, query == term { catalogRefreshing = false }
        }
        guard !(await OfflineStore.shared.isOffline(api: api)) else { return }
        do {
            try await Task.sleep(for: .milliseconds(220))
            let products: [Product]
            if let code {
                products = try await BarcodeQuery.lookup(code, api: api).map { [$0] } ?? []
            } else {
                products = try await api.searchProducts(query: query)
            }
            guard !Task.isCancelled, query == term else { return }
            if code == nil {
                cache.store(products, query: query, userID: owner)
                catalog = mergeProductSearch(recent: pending, catalog: products + saved, query: query)
            } else {
                catalog = products
            }
        } catch {
            // A failed refresh never clears offline matches or presents a second error.
        }
    }

    private func choose(_ product: Product) {
        selectedResultOffset = resultOffset
        if product.catalog == true, let barcode = product.barcode {
            searching = false
            resolve(barcode)
        } else {
            select(product)
        }
    }

    private func select(_ product: Product) {
        if let onProductSelected {
            onProductSelected(product)
            close()
        } else if trackerSearch != nil {
            withoutNavigationAnimation {
                searching = false
                path.append(FoodSelection(product: product))
            }
        } else {
            searching = false
            path.append(FoodSelection(product: product))
        }
    }

    private func withoutNavigationAnimation(_ update: () -> Void) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction, update)
    }

    private func resolve(_ barcode: String, fromCamera: Bool = false, label: LabelNutrition = LabelNutrition()) {
        guard !resolving else { return }
        resolving = true
        lookupTask = Task {
            defer {
                if !Task.isCancelled {
                    resolving = false
                    lookupTask = nil
                }
            }
            do {
                let product = try await api.resolveBarcode(barcode)
                try Task.checkCancellation()
                if let product {
                    if fromCamera {
                        showsCamera = false
                        scansOnEntry = false
                    }
                    select(product)
                } else {
                    presentBarcodeEditor(barcode, label: label)
                }
            } catch where !Task.isCancelled {
                actionError = ConnectionRegion.inlineMessage(for: error)
            } catch {}
        }
    }

    private func cancelBarcodeLookup() {
        lookupTask?.cancel()
        lookupTask = nil
        resolving = false
    }

    private func applySheetResult() {
        if closesSearchAfterSheet {
            closesSearchAfterSheet = false
            close()
        } else if let product = pendingProduct {
            pendingProduct = nil
            select(product)
        }
    }
}

/// In-memory suggestions only. A successful response always replaces the preview.
@MainActor
final class ProductSearchCache {
    static let shared = ProductSearchCache()

    private struct Result {
        let term: String
        let products: [Product]
        let expires: ContinuousClock.Instant
    }

    private var owner: String?
    private var results: [Result] = []

    func clear() {
        owner = nil
        results.removeAll()
    }

    func store(_ products: [Product], query: String, userID: String?, now: ContinuousClock.Instant = .now) {
        guard let userID, !userID.isEmpty, !query.isEmpty, BarcodeQuery.exactCode(query) == nil else { return }
        if owner != userID { clear() }
        owner = userID
        let term = query.lowercased()
        results.removeAll { $0.expires <= now || $0.term == term }
        results.insert(Result(term: term, products: Array(products.prefix(50)), expires: now.advanced(by: .seconds(600))), at: 0)
        if results.count > 12 { results.removeLast() }
    }

    func preview(_ query: String, userID: String?, now: ContinuousClock.Instant = .now) -> [Product] {
        guard let userID, owner == userID, !query.isEmpty, BarcodeQuery.exactCode(query) == nil else { return [] }
        let term = query.lowercased()
        let valid = results.filter { $0.expires > now }
        if let exact = valid.first(where: { $0.term == term }) { return exact.products }
        // Filter nearby searches once per edit, never during scrolling or layout.
        let candidates = valid.filter { $0.term.hasPrefix(term) || term.hasPrefix($0.term) }.prefix(3)
        let matches = mergeProductSearch(recent: candidates.flatMap(\.products), catalog: [], query: term)
        return Array(matches.prefix(50))
    }
}

private struct SearchRequest: Hashable {
    let query: String
    let retry: Int
}

private enum FoodSheet: Equatable {
    case basket, voice(recordImmediately: Bool), recipe, weight
    case editor(name: String, barcode: String, label: LabelNutrition = LabelNutrition())
}

private struct FoodSelection: Hashable {
    let product: Product

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.product.id == rhs.product.id }

    func hash(into hasher: inout Hasher) {
        hasher.combine(product.id)
    }
}

struct EditFoodEntryView: View {
    @Environment(RecordDeletionUndo.self) private var deletionUndo
    let api: APIClient
    let entry: Entry
    let onSaved: () -> Void
    let onDeleted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var replacement: Product?
    @State private var choosingProduct = false

    private var product: Product { replacement ?? entry.product }

    var body: some View {
        NavigationStack {
            FoodAmountForm(
                product: product,
                title: "Изменить порцию",
                buttonTitle: "Сохранить",
                initialGrams: entry.grams,
                initialMeal: entry.resolvedMeal ?? .breakfast,
                onCopy: { replacement = $0 },
                diary: PortionDiary(api: api, day: entry.date, excludedEntryID: entry.id),
                onBack: { choosingProduct = true },
                onClose: { dismiss() },
                onDelete: {
                    deletionUndo.schedule(.meal(entry.id), title: "Запись питания удалена") {
                        try await api.deleteEntry(id: entry.id, date: entry.date)
                        onDeleted()
                    }
                    dismiss()
                }
            ) { product, grams, meal in
                let productID = product.id == entry.product.id ? nil : product.id
                _ = try await api.updateEntry(id: entry.id, grams: grams, productID: productID, mealType: meal)
                onSaved()
                dismiss()
            }
        }
        .sheet(isPresented: $choosingProduct) {
            AddFoodView(api: api, day: entry.date, onProductSelected: { replacement = $0 }, onSaved: {})
                .presentationBackground(ExpCalcStyle.canvas)
        }
    }
}

private struct PortionDiary {
    let api: APIClient
    let day: String
    var excludedEntryID: String? = nil
    var snapshot: FoodDiarySnapshot? = nil
    var pending: [MealBasket.Item] = []

    func entries() async throws -> [Entry] {
        if let entries = snapshot?.entries { return entries }
        return try await api.entries(date: day)
    }

    func goals() async throws -> Goals {
        if let goals = snapshot?.goals { return goals }
        return try await api.goals(date: day).daily
    }
}

struct MealPicker: View {
    @Binding var selection: MealType?
    let initial: MealType?

    var body: some View {
        TimelineView(.everyMinute) { context in
            let current = selection ?? initial ?? MealType.inferred(at: context.date)
            Picker("Приём пищи", selection: Binding(get: { current }, set: { selection = $0 })) {
                ForEach(MealType.allCases, id: \.self) { meal in
                    Text(meal.title).tag(meal)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.mini)
            .accessibilityIdentifier("food.meal")
        }
    }
}

private struct FoodAmountForm: View {
    @Environment(RecordDeletionUndo.self) private var deletionUndo
    private let original: Product
    @State private var copySource: Product?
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
    let initialMeal: MealType?
    @State private var chosenMeal: MealType?
    @Binding private var draftMeal: MealType?
    @Binding private var draftGrams: String?

    @State private var grams: String
    @State private var saving = false
    @State private var failure: String?
    @State private var dayEntries: [Entry] = []
    @State private var dayGoals: Goals?
    @State private var confirmingDelete = false
    @State private var selectedServing: ProductServing?
    @State private var detailedServing: ProductServing?
    @State private var detailedServings: [ProductServing] = []
    @FocusState private var amountFocused: Bool

    init(
        product: Product,
        title: String,
        buttonTitle: String,
        initialGrams: Double? = nil,
        initialMeal: MealType? = nil,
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
        self.initialMeal = initialMeal ?? diary.api.selectedMeal
        self.onCopy = onCopy
        _draftMeal = draftMeal
        _chosenMeal = State(initialValue: draftMeal.wrappedValue)
        _draftGrams = draftGrams
        _dayEntries = State(initialValue: diary.snapshot?.entries ?? [])
        _dayGoals = State(initialValue: diary.snapshot?.entries == nil ? nil : diary.snapshot?.goals)
        _grams = State(initialValue: draftGrams.wrappedValue ?? initialGrams.map { $0.formatted(.number.grouping(.never)) } ?? "")
    }

    private var amount: Double? {
        guard let entered = foodNumber(grams), entered > 0 else { return nil }
        return finiteValue(entered * (selectedServing?.gramsPerUnit ?? 1))
    }

    private var defaultServing: ProductServing? { product.defaultServing ?? detailedServing }

    private var servingOptions: [ProductServing] {
        let options = [defaultServing].compactMap { $0 } + (product.servings ?? []) + detailedServings
        var accepted: [ProductServing] = []
        for option in options where option.key != "gram" && option.gramsPerUnit != nil {
            if !accepted.contains(where: { $0.key == option.key && $0.gramsPerUnit == option.gramsPerUnit }) {
                accepted.append(option)
            }
        }
        return accepted
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 8) {
                        FoodProductTitle(product: product)
                        Spacer(minLength: 0)
                        ExpIconButton(title: "Редактировать копию продукта", icon: "pencil", size: ExpCalcStyle.dayControlSize) {
                            amountFocused = false
                            var source = product
                            source.serving = defaultServing
                            source.servings = servingOptions
                            copySource = source
                        }
                        .accessibilityIdentifier("food.editCopy")
                        .disabled(saving)
                    }
                    FoodProductNutrients(product: product, serving: defaultServing)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(FoodSurface.field, in: .rect(cornerRadius: ExpCalcStyle.smallCardRadius))

                MealPicker(selection: $chosenMeal, initial: initialMeal)
                    .disabled(saving)

                VStack(alignment: .leading, spacing: 8) {
                    Text(onDelete == nil ? "Граммовка" : "Граммы")
                        .expFont(.subheadline, weight: .medium).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    if !servingOptions.isEmpty {
                        quickServingButtons
                    }
                    HStack(spacing: 8) {
                        TextField(selectedServing == nil ? "Граммы" : "Количество", text: $grams, prompt: Text("0"))
                            .keyboardType(.decimalPad)
                            .focused($amountFocused)
                            .multilineTextAlignment(.center)
                            .expFont(.title2, weight: .semibold).monospacedDigit()
                            .accessibilityIdentifier("foodAmount")
                        if servingOptions.isEmpty {
                            Text("г").foregroundStyle(.secondary)
                        } else {
                            servingPicker
                        }
                    }
                    .expInputSurface()
                }

                if let failure { Text(failure).expFont(.footnote).foregroundStyle(.red) }
                ExpPrimaryButton(title: saving ? "Сохраняем…" : buttonTitle, action: save)
                .disabled(amount == nil || saving)
                .accessibilityIdentifier("saveFoodAmount")
                if let amount { nutritionPreview(amount) }
                if let onDelete {
                    Button(role: .destructive) { confirmingDelete = true } label: {
                        Text("Удалить").frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.glass)
                    .tint(.primary)
                    .disabled(saving)
                    .confirmationDialog("Удалить запись?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                        Button("Удалить", role: .destructive) { submit(onDelete) }
                    }
                }
            }
            .padding(18)
        }
        .safeAreaInset(edge: .top, spacing: 8) {
            FoodPageHeader(title: title) {
                if let onBack {
                    FoodIconButton(title: backToDraft ? "Назад" : "Заменить", icon: backToDraft ? "chevron.left" : "arrow.left.arrow.right") {
                        draftMeal = chosenMeal
                        draftGrams = selectedServing == nil ? grams : amount.map(formatServingNumber)
                        amountFocused = false
                        onBack()
                    }
                    .accessibilityIdentifier(backToDraft ? "newProduct.portionBack" : "food.changeProduct")
                    .disabled(saving)
                }
                FoodIconButton(title: "Закрыть", icon: "xmark", action: onClose)
                    .accessibilityIdentifier("food.close")
                    .disabled(saving)
            }
        }
        .background(FoodSurface.canvas.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(title)
        .toolbar(.hidden, for: .navigationBar)
        .submitLabel(.return)
        .onSubmit(save)
        .interactiveDismissDisabled(saving)
        .sheet(item: $copySource) { source in
            ProductEditorView(api: diary.api, day: diary.day, copyFrom: source) { created in
                if let onCopy { onCopy(created) } else { edited = created }
                copySource = nil
            }
            .presentationBackground(ExpCalcStyle.canvas)
        }
        .onChange(of: product.id) {
            if let actual = amount { grams = formatServingNumber(actual) }
            selectedServing = nil
            detailedServing = nil
            detailedServings = []
        }
        .task(id: product.id) {
            guard product.externalSource == "yazio", product.servings?.isEmpty != false,
                  let hydrated = try? await diary.api.productServingDetails(id: product.id),
                  !Task.isCancelled else { return }
            detailedServing = hydrated.defaultServing
            detailedServings = hydrated.servings ?? []
        }
        .task {
#if os(iOS)
            if onDelete == nil, UIDevice.current.userInterfaceIdiom == .phone {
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
                dayEntries = result.filter { $0.id != diary.excludedEntryID }
                dayGoals = targets
            }
        }
    }

    private var servingPicker: some View {
        Menu {
            Button {
                applyServing(nil)
            } label: {
                if selectedServing == nil { Label("Граммы", fixedSymbol: "checkmark", size: 12) }
                else { Text("Граммы") }
            }
            ForEach(servingOptions, id: \.self) { serving in
                Button {
                    applyServing(serving)
                } label: {
                    if selectedServing == serving { Label(serving.unitLabel, fixedSymbol: "checkmark", size: 12) }
                    else { Text(serving.unitLabel) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(selectedServing?.name ?? "г")
                    .lineLimit(1)
                ExpSymbol("chevron.up.chevron.down", size: 11, weight: .semibold)
            }
            .expFont(.subheadline, weight: .medium)
            .foregroundStyle(.primary)
            .padding(.horizontal, 4)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Единица порции")
        .accessibilityValue(selectedServing?.unitLabel ?? "Граммы")
        .accessibilityIdentifier("food.serving")
    }

    private func applyServing(_ serving: ProductServing?) {
        guard selectedServing != serving else { return }
        let actual = amount
        selectedServing = serving
        if let actual {
            grams = formatServingNumber(actual / (serving?.gramsPerUnit ?? 1))
        } else if let serving {
            grams = formatServingNumber(serving.quantity)
        }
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
        let isSelected = selectedServing == serving
        return Button {
            applyServing(serving)
        } label: {
            Text(serving?.unitLabel ?? "Граммы")
                .expFont(.subheadline, weight: .medium)
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.glass)
        .tint(isSelected ? ExpCalcStyle.green : .primary)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func nutritionPreview(_ amount: Double) -> some View {
        let energy = preview(.energy, amount: amount)
        let rows = [energy, preview(.protein, amount: amount), preview(.fat, amount: amount), preview(.carbs, amount: amount)]
        return VStack(spacing: 0) {
            if let goals = dayGoals, goals.cal.isFinite, goals.cal > 0,
               let current = energy.current, let added = energy.added {
                let progress = NutritionProgress(value: current + added, goal: goals.cal, mode: goals.goalMode)
                HStack(spacing: 10) {
                    NutritionProgressBar(
                        progress: progress, color: ExpCalcStyle.greenGradient,
                        track: Color.primary.opacity(0.06), height: 6.8
                    )
                    Text(progress.ratio, format: .percent.precision(.fractionLength(0)))
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                }
                .padding(.bottom, 8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Дневная цель по калориям с этой порцией")
                .accessibilityValue(progress.ratio.formatted(.percent.precision(.fractionLength(0))))
            }
            HStack(spacing: 6) {
                Color.clear.frame(width: 18, height: 1).accessibilityHidden(true)
                previewColumn("сейчас").foregroundStyle(.secondary)
                previewColumn("+").fontWeight(.semibold).accessibilityLabel("В порции")
                previewColumn("осталось").foregroundStyle(.secondary)
            }
            .padding(.bottom, 6)
            Divider()
            ForEach(rows, id: \.kind) { row in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(row.kind.abbreviation)
                        .fontWeight(.semibold)
                        .foregroundStyle(row.kind.color)
                        .frame(width: 18, alignment: .leading)
                    previewColumn(row.formatted(row.current)).foregroundStyle(.secondary)
                    previewColumn(row.added.map { "+\(row.formatted($0))" } ?? "—")
                        .fontWeight(.semibold)
                    previewColumn(row.formatted(row.remaining))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.kind.title)
                .accessibilityValue("Сейчас \(row.formatted(row.current)), в порции \(row.formatted(row.added)), осталось \(row.formatted(row.remaining))")
                if row.kind != .energy, let goals = dayGoals,
                   let current = row.current, let added = row.added, goals[keyPath: row.kind.goal] > 0 {
                    NutritionProgressBar(
                        progress: NutritionProgress(value: current + added, goal: goals[keyPath: row.kind.goal], mode: goals.goalMode),
                        color: row.kind.color, track: Color.primary.opacity(0.06), height: 4
                    )
                    .padding(.bottom, 6)
                }
                if row.kind != .carbs { Divider() }
            }
        }
        .expFont(.caption).monospacedDigit()
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(FoodSurface.field, in: .rect(cornerRadius: ExpCalcStyle.smallCardRadius))
    }

    private func previewColumn(_ value: String) -> some View {
        Text(value)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func preview(_ kind: NutritionInput, amount: Double) -> PortionPreviewRow {
        let nutrient = kind.nutrient
        let visibleEntries = dayEntries.filter { !deletionUndo.isHidden(.meal($0.id)) }
        let portions = visibleEntries.compactMap { entry in
            entry.product.diaryNutrient(nutrient, grams: entry.grams)
        }
        let pending = diary.pending.compactMap { $0.product.diaryNutrient(nutrient, grams: $0.grams) }
        let complete = portions.count == visibleEntries.count && pending.count == diary.pending.count
        let current = dayGoals != nil && complete ? finiteValue(portions.reduce(0, +) + pending.reduce(0, +)) : nil
        let added = product.diaryNutrient(nutrient, grams: amount)
        let remaining: Double?
        if let current, let added, let goal = dayGoals?[keyPath: kind.goal] {
            remaining = finiteValue(goal - current - added).map { max(0, $0) }
        } else {
            remaining = nil
        }
        return PortionPreviewRow(kind: kind, current: current, added: added, remaining: remaining)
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

private struct PortionPreviewRow {
    let kind: NutritionInput
    let current: Double?
    let added: Double?
    let remaining: Double?

    func formatted(_ value: Double?) -> String {
        value.map { diaryNumber($0, digits: 0...(kind == .energy ? 0 : 1)) } ?? "—"
    }
}

private func finiteValue(_ value: Double?) -> Double? {
    guard let value, value.isFinite else { return nil }
    return value
}

struct ProductCreationSheet<Portion: View>: View {
    let api: APIClient
    let day: String
    var name = ""
    var barcode = ""
    var label = LabelNutrition()
    var onPortionSaved: () -> Void = {}
    @ViewBuilder var portion: (Product) -> Portion

    @State private var product: Product?

    var body: some View {
        if let product {
            portion(product)
        } else {
            ProductEditorView(api: api, day: day, name: name, barcode: barcode, label: label, onPortionSaved: onPortionSaved) {
                product = $0
            }
        }
    }
}

struct ProductEditorView: View {
    let api: APIClient
    let day: String
    private let copyOf: String?
    let onPortionSaved: () -> Void
    let onExistingSelected: ((Product) -> Void)?
    let onSaved: (Product) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var name: String
    @State private var barcode: String
    @State private var brand = ""
    @State private var servings: [ServingField] = []
    @State private var editorScroll = ScrollPosition()
    @State private var nutrition: [NutritionInput: String] = [:]
    @State private var overlongNutritionFields: Set<NutritionInput> = []
    @State private var inferredField: NutritionInput?
    @State private var saving = false
    @State private var estimating = false
    @State private var failure: String?
    @State private var estimateNote: String?
    @State private var showsBarcodeCamera = false
    @State private var showsBarcodeLookup = false
    @State private var existingProduct: Product?
    @State private var checkedCode: String?
    @State private var barcodeTask: Task<Void, Never>?
    @State private var barcodeFailure: String?
    @FocusState private var focusedField: EditorField?

    private enum EditorField: Hashable {
        case name, brand, barcode, nutrition(NutritionInput), serving(String), servingName(String)
    }

    init(
        api: APIClient,
        day: String,
        copyFrom: Product? = nil,
        name: String = "",
        barcode: String = "",
        label: LabelNutrition = LabelNutrition(),
        onPortionSaved: @escaping () -> Void = {},
        onExistingSelected: ((Product) -> Void)? = nil,
        onSaved: @escaping (Product) -> Void
    ) {
        self.api = api
        self.day = day
        self.onPortionSaved = onPortionSaved
        self.onExistingSelected = onExistingSelected
        self.onSaved = onSaved
        copyOf = copyFrom?.id
        _name = State(initialValue: ProductLimits.name(copyFrom?.name ?? name))
        _barcode = State(initialValue: copyFrom == nil ? barcode : "")
        _checkedCode = State(initialValue: BarcodeQuery.exactCode(barcode))
        if label.hasValues {
            _nutrition = State(initialValue: Self.readValues(label))
            _estimateNote = State(initialValue: "Считано с упаковки. Проверь значения перед сохранением.")
        }
        if let source = copyFrom {
            _brand = State(initialValue: ProductLimits.brand(source.brand) ?? "")
            var values: [NutritionInput: String] = [:]
            for field in NutritionInput.allCases {
                if let value = source[keyPath: field.nutrient], value.isFinite {
                    values[field] = value.formatted(.number.grouping(.never))
                }
            }
            _nutrition = State(initialValue: values)
            _servings = State(initialValue: ServingField.fields(for: source))
        }
    }

    private var cleanName: String { ProductLimits.name(name) }
    private var cleanBrand: String? { ProductLimits.brand(brand) }

    private var draft: ProductDraft? {
        let units = servings.compactMap(\.value)
        guard !cleanName.isEmpty, units.count == servings.count, !hasDuplicateUnit,
              let kcal = nutritionValue(.energy),
              let protein = nutritionValue(.protein),
              let fat = nutritionValue(.fat),
              let carbs = nutritionValue(.carbs)
        else { return nil }

        return ProductDraft(
            name: cleanName, brand: cleanBrand, barcode: nonemptyFoodText(barcode),
            caloriesPer100g: kcal, proteinPer100g: protein, fatPer100g: fat, carbsPer100g: carbs,
            servings: units.isEmpty && copyOf == nil ? nil : units, copyOf: copyOf
        )
    }

    var body: some View {
        let showingBarcodeFlow = showsBarcodeCamera || showsBarcodeLookup || existingProduct != nil
        editor
            .accessibilityHidden(showingBarcodeFlow)
            .allowsHitTesting(!showingBarcodeFlow)
            .overlay {
                if showsBarcodeLookup {
                    BarcodeLookupPage(
                        api: api, initialCode: barcode,
                        onBack: { showsBarcodeLookup = false },
                        onSelect: showExistingProduct,
                        onMissing: useBarcode,
                        onScan: openBarcodeCamera
                    )
                    .background(FoodSurface.canvas.ignoresSafeArea())
                    .accessibilityHidden(showsBarcodeCamera)
                    .allowsHitTesting(!showsBarcodeCamera)
                }
                if let existingProduct {
                    existingProductPortion(existingProduct)
                }
            }
            .overlay {
                if showsBarcodeCamera {
                    BarcodeCameraOverlay(
                        onCode: checkBarcode,
                        onNutrition: { label in
                            closeBarcodeCamera()
                            showsBarcodeLookup = false
                            applyLabel(label)
                        },
                        onName: cleanName.isEmpty || cleanBrand == nil ? { text in
                            closeBarcodeCamera()
                            showsBarcodeLookup = false
                            if cleanName.isEmpty { name = ProductLimits.name(text) }
                            else if cleanBrand == nil { brand = ProductLimits.brand(text) ?? "" }
                        } : nil,
                        ignoredCode: checkedCode == barcode ? checkedCode : nil,
                        onBack: closeBarcodeCamera,
                        onManual: { closeBarcodeCamera(); showsBarcodeLookup = true },
                        resolving: barcodeTask != nil
                    )
                }
            }
            .animation(.easeInOut(duration: 0.24), value: showsBarcodeCamera)
            .interactiveDismissDisabled(saving || showingBarcodeFlow)
            .onDisappear { barcodeTask?.cancel() }
            .alert("Не удалось проверить штрихкод", isPresented: Binding(
                get: { barcodeFailure != nil },
                set: { if !$0 { barcodeFailure = nil } }
            )) {
                Button("OK", role: .cancel) { barcodeFailure = nil }
            } message: {
                Text(barcodeFailure ?? "")
            }
    }

    private var editor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(copyOf == nil ? "Новый продукт" : "Копия продукта").expFont(.title2, weight: .semibold).accessibilityAddTraits(.isHeader)
                        Text("Калорийность и БЖУ на 100 грамм").expFont(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    FoodIconButton(title: "Закрыть", icon: "xmark") { dismiss() }
                        .disabled(saving)
                }
                labeledField("Название") {
                    TextField("Название", text: Binding(
                        get: { name },
                        set: { name = ProductLimits.limitInput($0, maximumLength: ProductLimits.maxNameLength) }
                    ), prompt: Text("Гречка варёная"))
                        .textInputAutocapitalization(.sentences)
                        .focused($focusedField, equals: .name)
                        .accessibilityIdentifier("newProduct.name")
                }
                labeledField("Бренд / производитель") {
                    TextField("Бренд", text: Binding(
                        get: { brand },
                        set: { brand = ProductLimits.limitInput($0, maximumLength: ProductLimits.maxBrandLength) }
                    ), prompt: Text("Необязательно"))
                        .focused($focusedField, equals: .brand)
                        .accessibilityLabel("Бренд")
                }
                if copyOf == nil {
                    labeledField("Штрихкод") {
                        HStack(spacing: 10) {
                            TextField("Штрихкод", text: $barcode, prompt: Text("Необязательно"))
                                .keyboardType(.numberPad)
                                .monospacedDigit()
                                .focused($focusedField, equals: .barcode)
                                .accessibilityIdentifier("newProduct.barcode")
                            Button(action: openBarcodeCamera) {
                                ExpSymbol("barcode.viewfinder", size: 20)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.primary)
                            .padding(.vertical, -7)
                            .padding(.trailing, -10)
                            .disabled(saving || estimating)
                            .accessibilityLabel("Сканировать штрихкод или упаковку")
                            .accessibilityIdentifier("newProduct.scanBarcode")
                        }
                    }
                }
                Button {
                    estimate()
                } label: {
                    Group {
                        if estimating { ProgressView("AI считает КБЖУ…") }
                        else { Label("Заполнить через AI", fixedSymbol: "sparkles") }
                    }
                    .frame(maxWidth: .infinity, minHeight: 29)
                }
                .buttonStyle(.glass)
                .tint(.primary)
                .disabled(cleanName.count < 2 || saving || estimating || ConnectionPresenter.shared.isOffline)

                if let estimateNote { Text(estimateNote).expFont(.footnote).foregroundStyle(.secondary) }
                VStack(alignment: .leading, spacing: 9) {
                    Text("Пищевая ценность на 100 г")
                        .expFont(.subheadline, weight: .medium).foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: dynamicType.isAccessibilitySize ? 1 : 2),
                        spacing: 10
                    ) {
                        ForEach(NutritionInput.allCases) { field in
                            labeledField(field.title) {
                                TextField(field.title, text: Binding(
                                    get: { nutrition[field] ?? "" },
                                    set: { updateNutrition(field, text: $0) }
                                ), prompt: Text("0"))
                                .keyboardType(.decimalPad).monospacedDigit()
                                .focused($focusedField, equals: .nutrition(field))
                                .accessibilityLabel(field.title)
                                .disabled(estimating || saving)
                            }
                        }
                    }
                    Text(inferredField.map { "Рассчитано автоматически: \($0.title)" }
                         ?? "Введи любые три значения, и четвёртое рассчитается автоматически.")
                        .expFont(.footnote).foregroundStyle(.secondary)
                    if let validation = nutritionValidationMessage {
                        Text(validation).expFont(.footnote).foregroundStyle(.red)
                    }
                }
                servingEditor
                if let failure { Text(failure).expFont(.footnote).foregroundStyle(.red) }
                ExpPrimaryButton(title: saving ? "Сохраняем…" : (copyOf == nil ? "Создать продукт" : "Создать копию"), action: save)
                .disabled(draft == nil || saving || estimating)
                .accessibilityIdentifier("saveNewProduct")
            }
            .padding(18)
        }
        .scrollPosition($editorScroll)
        .onScrollGeometryChange(for: CGFloat.self) { $0.visibleRect.height } action: { old, new in
            if new < old, case .servingName = focusedField {
                editorScroll.scrollTo(edge: .bottom)
            }
        }
        .onChange(of: servings.count) { old, new in
            if new > old { editorScroll.scrollTo(edge: .bottom) }
        }
        .background(FoodSurface.canvas.ignoresSafeArea())
        .submitLabel(.return)
        .onSubmit(save)
        .scrollDismissesKeyboard(.interactively)
    }

    private struct ServingField: Identifiable {
        static let keys = [
            "portion", "piece", "slice", "package", "bag", "bottle", "can", "bar",
            "glass", "cup", "bowl", "tablespoon", "teaspoon", "cookie", "candy"
        ]
        let id: String
        var grams = ""
        var customName: String? = nil

        var title: String {
            if let customName { return nonemptyFoodText(customName) ?? "Название порции" }
            let name = ProductServing(key: id, quantity: 1, grams: 1).name
            return name.prefix(1).uppercased() + name.dropFirst()
        }

        var weight: Double? {
            guard grams.count <= 24, let mass = foodNumber(grams), mass > 0, mass <= 100_000 else { return nil }
            return mass
        }

        var value: ProductServing? {
            guard let mass = weight else { return nil }
            if let customName {
                guard let name = nonemptyFoodText(customName) else { return nil }
                return ProductServing(key: ProductServing.customPrefix + name, quantity: 1, grams: mass)
            }
            return ProductServing(key: id, quantity: 1, grams: mass)
        }

        static func fields(for product: Product) -> [ServingField] {
            var fields: [ServingField] = []
            for serving in [product.serving].compactMap({ $0 }) + (product.servings ?? []) {
                let key = ["each", "whole"].contains(serving.key) ? "piece" : serving.key
                guard keys.contains(key) || serving.customName != nil, !fields.contains(where: { $0.id == key }),
                      let mass = serving.gramsPerUnit else { continue }
                fields.append(ServingField(id: key, grams: mass.formatted(.number.grouping(.never)), customName: serving.customName))
            }
            return fields
        }
    }

    private var hasDuplicateUnit: Bool {
        let titles = servings.map { field in
            field.customName.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? field.title
        }.filter { !$0.isEmpty }.map { $0.lowercased() }
        return Set(titles).count != titles.count
    }

    private var servingEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !servings.isEmpty {
                Text("Вес одной единицы")
                    .expFont(.subheadline, weight: .medium).foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(servings) { field in
                let key = field.id
                let title = field.title
                if field.customName != nil {
                    TextField("Название порции", text: Binding(
                        get: { servings.first { $0.id == key }?.customName ?? "" },
                        set: { text in
                            guard let index = servings.firstIndex(where: { $0.id == key }) else { return }
                            servings[index].customName = String(text.filter { !$0.isNewline && !$0.unicodeScalars.contains { $0.properties.generalCategory == .control } }.prefix(32))
                        }
                    ))
                    .focused($focusedField, equals: .servingName(key))
                    .accessibilityIdentifier("newProduct.servingName")
                    .expInputSurface()
                }
                HStack(spacing: 8) {
                    let layout = dynamicType.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                        : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        Text(field.customName == nil ? title : "Вес").expFont(.subheadline)
                        HStack(spacing: 6) {
                            TextField("Вес", text: Binding(
                                get: { servings.first { $0.id == key }?.grams ?? "" },
                                set: { text in
                                    guard let index = servings.firstIndex(where: { $0.id == key }) else { return }
                                    servings[index].grams = text
                                }
                            ), prompt: Text("0"))
                                .keyboardType(.decimalPad)
                                .monospacedDigit()
                                .multilineTextAlignment(.trailing)
                                .focused($focusedField, equals: .serving(key))
                                .accessibilityLabel("Вес в граммах · \(title)")
                                .accessibilityIdentifier(field.customName == nil ? "newProduct.serving.\(key)" : "newProduct.customWeight")
                            Text("г").foregroundStyle(.secondary)
                        }
                        .frame(minWidth: 84)
                    }
                    .expInputSurface()
                    Button(role: .destructive) {
                        if focusedField == .serving(key) || focusedField == .servingName(key) { focusedField = nil }
                        servings.removeAll { $0.id == key }
                    } label: {
                        ExpSymbol("minus.circle", size: 20)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.red)
                    .accessibilityLabel("Удалить · \(title)")
                }
                if field.weight == nil && !field.grams.isEmpty {
                    Text("Укажи вес больше 0 и до 100 000 г.")
                        .expFont(.footnote).foregroundStyle(.red)
                }
            }
            if hasDuplicateUnit {
                Text("Такое название порции уже есть.").expFont(.footnote).foregroundStyle(.red)
            }
            if servings.count < ServingField.keys.count {
                Menu {
                    Button("Своё название порции") {
                        let key = UUID().uuidString
                        servings.append(ServingField(id: key, customName: ""))
                        focusedField = .servingName(key)
                    }
                    Divider()
                    ForEach(ServingField.keys, id: \.self) { key in
                        if !servings.contains(where: { $0.id == key }) {
                            let field = ServingField(id: key)
                            Button(field.title) {
                                servings.append(field)
                                focusedField = .serving(key)
                            }
                        }
                    }
                } label: {
                    Label("Создать порцию", fixedSymbol: "plus")
                        .frame(maxWidth: .infinity, minHeight: 29)
                }
                .buttonStyle(.glass)
                .tint(.primary)
                .menuOrder(.fixed)
                .accessibilityIdentifier("newProduct.addServing")
            }
        }
        .disabled(saving)
    }

    private func openBarcodeCamera() {
        focusedField = nil
        showsBarcodeCamera = true
    }

    private func closeBarcodeCamera() {
        barcodeTask?.cancel()
        barcodeTask = nil
        showsBarcodeCamera = false
    }

    private static func readValues(_ label: LabelNutrition) -> [NutritionInput: String] {
        let fields: [NutritionInput: Double?] = [
            .energy: label.calories, .protein: label.protein, .fat: label.fat, .carbs: label.carbs
        ]
        return fields.compactMapValues { $0?.formatted(.number.grouping(.never)) }
    }

    private func applyLabel(_ label: LabelNutrition) {
        guard label.hasValues else { return }
        let values = Self.readValues(label)
        for (key, value) in values where nutrition[key, default: ""].isEmpty || inferredField == key {
            nutrition[key] = value
            overlongNutritionFields.remove(key)
            if inferredField == key { inferredField = nil }
        }
        estimateNote = "Считано с упаковки. Проверь значения перед сохранением."
    }

    private func checkBarcode(_ code: String, label: LabelNutrition) {
        guard showsBarcodeCamera, barcodeTask == nil else { return }
        barcodeTask = Task {
            do {
                let match = try await api.resolveBarcode(code)
                try Task.checkCancellation()
                barcodeTask = nil
                if let match { showExistingProduct(match) }
                else { useBarcode(code); applyLabel(label) }
            } catch where !Task.isCancelled {
                barcodeTask = nil
                barcodeFailure = ConnectionRegion.inlineMessage(for: error)
            } catch {}
        }
    }

    private func useBarcode(_ code: String) {
        checkedCode = code
        barcode = code
        closeBarcodeCamera()
        showsBarcodeLookup = false
    }

    private func showExistingProduct(_ product: Product) {
        closeBarcodeCamera()
        showsBarcodeLookup = false
        if let onExistingSelected { onExistingSelected(product) }
        else { existingProduct = product }
    }

    private func existingProductPortion(_ product: Product) -> some View {
        FoodAmountForm(
            product: product,
            title: "Порция",
            buttonTitle: "Добавить в дневник",
            diary: PortionDiary(api: api, day: day),
            onBack: { existingProduct = nil },
            backToDraft: true,
            onClose: { existingProduct = nil }
        ) { product, grams, meal in
            _ = try await api.forMeal(meal).addEntry(productID: product.id, grams: grams, date: day)
            existingProduct = nil
            onPortionSaved()
        }
    }

    private func labeledField(_ title: String, @ViewBuilder input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).expFont(.subheadline, weight: .medium).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            input().expInputSurface()
        }
    }

    private var nutritionValidationMessage: String? {
        if let invalid = NutritionInput.allCases.first(where: {
            nonemptyFoodText(nutrition[$0] ?? "") != nil && nutritionValue($0) == nil
        }) {
            return "\(invalid.title): укажи число от 0 до \(invalid.maximum)."
        }
        if let target = inferredField, let inferred = inferredNutritionValue(target), target.bounded(inferred) == nil {
            return "Не удалось рассчитать допустимое значение. Проверь остальные поля КБЖУ."
        }
        return nil
    }

    private func nutritionValue(_ field: NutritionInput) -> Double? {
        guard !overlongNutritionFields.contains(field) else { return nil }
        return field.bounded(foodNumber(nutrition[field] ?? ""))
    }

    private func inferredNutritionValue(_ target: NutritionInput) -> Double? {
        let known = NutritionInput.allCases.filter { $0 != target }
        let values = known.compactMap { field in nutritionValue(field).map { $0 * field.energyFactor } }
        guard values.count == known.count else { return nil }
        return -values.reduce(0, +) / target.energyFactor
    }

    private func updateNutrition(_ field: NutritionInput, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let input = String(trimmed.prefix(24))
        nutrition[field] = input
        if trimmed.count > input.count { overlongNutritionFields.insert(field) }
        else { overlongNutritionFields.remove(field) }
        if inferredField == field { inferredField = nil }
        if inferredField == nil {
            let empty = NutritionInput.allCases.filter { nonemptyFoodText(nutrition[$0] ?? "") == nil }
            if empty.count == 1 { inferredField = empty.first }
        }
        guard let target = inferredField else { return }
        guard let value = target.bounded(inferredNutritionValue(target)) else {
            nutrition[target] = ""
            return
        }
        nutrition[target] = value.formatted(.number.grouping(.never).precision(.fractionLength(0...1)))
    }

    private func estimate() {
        estimating = true
        failure = nil
        let requestedName = cleanName
        let requestedBrand = cleanBrand
        Task {
            defer { estimating = false }
            do {
                let result = try await api.estimateProduct(name: requestedName, brand: requestedBrand)
                guard requestedName == cleanName, requestedBrand == cleanBrand else { return }
                if let suggestedBrand = ProductLimits.brand(result.brand), cleanBrand == nil { brand = suggestedBrand }
                nutrition = [
                    .energy: String(result.caloriesPer100g),
                    .protein: String(result.proteinPer100g),
                    .fat: String(result.fatPer100g),
                    .carbs: String(result.carbsPer100g)
                ]
                overlongNutritionFields.removeAll()
                inferredField = nil
                let confidence = switch result.confidence {
                case "high": "Высокая уверенность оценки"
                case "medium": "Средняя уверенность оценки"
                case "low": "Низкая уверенность оценки"
                default: "Приблизительные значения"
                }
                estimateNote = [confidence, result.notes ?? "Проверь значения перед сохранением."]
                    .joined(separator: ". ")
            } catch { failure = ConnectionRegion.inlineMessage(for: error) }
        }
    }

    private func save() {
        guard let draft, !saving, !estimating else { return }
        saving = true
        failure = nil
        Task {
            defer { saving = false }
            do {
                let product = try await api.createProduct(draft)
                onSaved(product)
            } catch { failure = ConnectionRegion.inlineMessage(for: error) }
        }
    }
}

private enum NutritionInput: String, CaseIterable, Identifiable {
    case energy, protein, fat, carbs
    var id: Self { self }

    var title: String {
        switch self {
        case .energy: "Калории"
        case .protein: "Белки, г"
        case .fat: "Жиры, г"
        case .carbs: "Углеводы, г"
        }
    }

    var energyFactor: Double {
        switch self {
        case .energy: -1
        case .protein, .carbs: 4
        case .fat: 9
        }
    }

    var maximum: Int { self == .energy ? ProductLimits.maxCalories : ProductLimits.maxMacro }

    func bounded(_ value: Double?) -> Double? {
        self == .energy ? ProductLimits.calories(value) : ProductLimits.macro(value)
    }

    var abbreviation: String {
        switch self {
        case .energy: "К"
        case .protein: "Б"
        case .fat: "Ж"
        case .carbs: "У"
        }
    }

    var color: Color {
        switch self {
        case .energy: .primary
        case .protein: .green
        case .fat: .orange
        case .carbs: .purple
        }
    }

    var nutrient: KeyPath<Product, Double?> {
        switch self {
        case .energy: \.caloriesPer100g
        case .protein: \.proteinPer100g
        case .fat: \.fatPer100g
        case .carbs: \.carbsPer100g
        }
    }

    var goal: KeyPath<Goals, Double> {
        switch self {
        case .energy: \.cal
        case .protein: \.prot
        case .fat: \.fat
        case .carbs: \.carb
        }
    }
}

struct ProductNutritionRow: View {
    let product: Product

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            FoodProductTitle(product: product)
            FoodProductNutrients(product: product, serving: product.defaultServing)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }
}

private struct FoodProductTitle: View {
    let product: Product

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(ProductLimits.name(product.name))
                .expFont(.headline)
                .fixedSize(horizontal: false, vertical: true)
            if let brand = ProductLimits.brand(product.brand) {
                Text(brand)
                    .expFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct FoodProductNutrients: View {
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
        Text(serving?.defaultLabel ?? "100 г")
            .fixedSize(horizontal: inline, vertical: true)
            .foregroundStyle(.secondary)
    }

    private func nutrients(inline: Bool) -> some View {
        ForEach(NutritionInput.allCases) { kind in
            let value = product.diaryNutrient(kind.nutrient, grams: grams).map { value in
                "\(diaryNumber(value))\(kind == .energy ? " ккал" : "")"
            } ?? "—"
            Text(kind == .energy ? value : "\(kind.abbreviation) \(value)")
                .fontWeight(kind == .energy ? .semibold : .regular)
                .foregroundStyle(kind == .energy ? Color.primary : Color.secondary)
                .fixedSize(horizontal: inline, vertical: true)
                .accessibilityLabel("\(kind.title) \(value)")
        }
    }
}

extension Product {
    var defaultServing: ProductServing? {
        if let serving, serving.gramsPerUnit != nil { return serving }
        return servings?.first { $0.gramsPerUnit != nil }
    }
}

extension ProductServing {
    var name: String { names.0 }

    var unitLabel: String {
        "\(customName ?? name.capitalized) · \(formatServingNumber(gramsPerUnit ?? 0)) г"
    }

    var defaultLabel: String {
        let mass = "\(formatServingNumber(grams)) г"
        guard key != "gram" else { return mass }
        let unit: String
        if let integer = Int(exactly: quantity) {
            let last = integer % 10
            let decade = integer % 100
            unit = (11...14).contains(decade) ? names.2 : last == 1 ? names.0 : (2...4).contains(last) ? names.1 : names.2
        } else {
            unit = names.1
        }
        return "\(formatServingNumber(quantity)) \(unit) (\(mass))"
    }

    private var names: (String, String, String) {
        if let customName { return (customName, customName, customName) }
        return switch key {
        case "slice": ("кусочек", "кусочка", "кусочков")
        case "piece", "each", "whole": ("штука", "штуки", "штук")
        case "package": ("упаковка", "упаковки", "упаковок")
        case "bag": ("пакет", "пакета", "пакетов")
        case "bottle": ("бутылка", "бутылки", "бутылок")
        case "can": ("банка", "банки", "банок")
        case "bar": ("батончик", "батончика", "батончиков")
        case "glass": ("стакан", "стакана", "стаканов")
        case "cup": ("чашка", "чашки", "чашек")
        case "bowl": ("миска", "миски", "мисок")
        case "tablespoon": ("столовая ложка", "столовые ложки", "столовых ложек")
        case "teaspoon": ("чайная ложка", "чайные ложки", "чайных ложек")
        case "cookie": ("печенье", "печенья", "печений")
        case "candy": ("конфета", "конфеты", "конфет")
        default: ("порция", "порции", "порций")
        }
    }
}

private enum FoodSurface {
    static let field = Color(.secondarySystemGroupedBackground)
    static let canvas = Color(.systemGroupedBackground)
}

struct FoodPageHeader<Actions: View>: View {
    let title: String?
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(alignment: .top) {
            if let title {
                Text(title)
                    .expFont(.title2, weight: .semibold)
                    .frame(minHeight: ExpCalcStyle.searchControlSize)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            actions()
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
    }
}

struct FoodIconButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .frame(width: ExpCalcStyle.searchControlSize, height: ExpCalcStyle.searchControlSize)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(title)
    }
}

private func nonemptyFoodText(_ text: String) -> String? {
    let result = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return result.isEmpty ? nil : result
}

func foodNumber(_ text: String) -> Double? {
    let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: ",", with: ".")
    guard let value = Double(normalized), value.isFinite, value >= 0 else { return nil }
    return value
}

func formatServingNumber(_ number: Double) -> String {
    diaryNumber(number, digits: 0...3)
}
