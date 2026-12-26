import ExpotionDesign
import SwiftUI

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
    @Environment(\.featureAccess) private var features
    let api: APIClient
    let day: String
    let onPortionSaved: () -> Void
    let onExistingSelected: ((Product) -> Void)?
    let onSaved: (Product) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.expUsesLargeLayout) private var large
    @Environment(AccountSettings.self) private var account
    @State private var requestAI = false
    @State private var model: ProductEditorModel
    @State private var showsBarcodeCamera = false
    @State private var showsBarcodeLookup = false
    @State private var existingProduct: Product?
    @State private var checkedCode: String?
    @State private var barcodeTask: Task<Void, Never>?
    @State private var barcodeFailure: String?
    @FocusState private var focusedField: EditorField?

    enum EditorField: Hashable {
        case name, brand, barcode, nutrition(NutritionInput), serving(String), servingName(String)
    }

    init(
        api: APIClient,
        day: String,
        copyFrom: Product? = nil,
        editing: Product? = nil,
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
        let form = editing.map { ProductEditorForm(editing: $0) }
            ?? ProductEditorForm(copyFrom: copyFrom, name: name, barcode: barcode, label: label)
        _checkedCode = State(initialValue: BarcodeQuery.exactCode(form.barcode))
        let products = api.productRepository
        _model = State(initialValue: ProductEditorModel(
            form: form, writer: products, estimator: products, resolver: products
        ))
    }

    var body: some View {
        let showingBarcodeFlow = showsBarcodeCamera || showsBarcodeLookup || existingProduct != nil
        editor
            .accessibilityHidden(showingBarcodeFlow)
            .allowsHitTesting(!showingBarcodeFlow)
            .overlay {
                if showsBarcodeLookup {
                    BarcodeLookupPage(
                        api: api, initialCode: model.form.barcode,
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
                            model.form.applyLabel(label)
                        },
                        onName: model.form.cleanName.isEmpty || model.form.cleanBrand == nil ? { text in
                            closeBarcodeCamera()
                            showsBarcodeLookup = false
                            if model.form.cleanName.isEmpty { model.form.name = ProductLimits.name(text) }
                            else if model.form.cleanBrand == nil { model.form.brand = ProductLimits.brand(text) ?? "" }
                        } : nil,
                        ignoredCode: checkedCode == model.form.barcode ? checkedCode : nil,
                        onBack: closeBarcodeCamera,
                        onManual: { closeBarcodeCamera(); showsBarcodeLookup = true },
                        resolving: barcodeTask != nil
                    )
                }
            }
            .animation(.easeInOut(duration: 0.24), value: showsBarcodeCamera)
            .interactiveDismissDisabled(model.saving || showingBarcodeFlow)
            .onDisappear { barcodeTask?.cancel() }
            .alert(L("Не удалось проверить штрихкод"), isPresented: Binding(
                get: { barcodeFailure != nil },
                set: { if !$0 { barcodeFailure = nil } }
            )) {
                Button("OK", role: .cancel) { barcodeFailure = nil }
            } message: {
                Text(barcodeFailure ?? "")
            }
    }

    private var title: String {
        if model.form.editingID != nil { return L("Редактировать продукт") }
        return model.form.copyOf == nil ? L("Новый продукт") : L("Копия продукта")
    }

    private var saveTitle: String {
        if model.saving { return L("Сохраняем…") }
        if model.form.editingID != nil { return L("Сохранить изменения") }
        return model.form.copyOf == nil ? L("Создать продукт") : L("Создать копию")
    }

    private var editor: some View {
        VStack(spacing: 0) {
            if large {
                closeButton
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
            }
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        heading
                        identityFields
                        estimateAction
                        nutritionFields
                        ServingEditor(form: $model.form, focusedField: $focusedField)
                            .disabled(model.saving)
                        if let failure = model.failure { Text(failure).expFont(.footnote).foregroundStyle(.red) }
                        ExpPrimaryButton(title: saveTitle, action: save)
                            .disabled(model.form.draft == nil || model.saving || model.estimating)
                            .accessibilityIdentifier("saveNewProduct")
                            .id("product.save")
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, large ? 4 : 18)
                    .padding(.bottom, 18)
                }
                .onScrollGeometryChange(for: CGFloat.self) { $0.visibleRect.height } action: { old, new in
                    guard new < old else { return }
                    if large, let focusedField {
                        reader.scrollTo(focusedField, anchor: .center)
                    } else if case .servingName = focusedField {
                        reader.scrollTo("product.save", anchor: .bottom)
                    }
                }
                .onChange(of: model.form.servings.count) { old, new in
                    guard new > old else { return }
                    // At AX sizes the save button can be a whole screen below the new serving.
                    if large, let focusedField { reader.scrollTo(focusedField, anchor: .center) }
                    else { reader.scrollTo("product.save", anchor: .bottom) }
                }
            }
        }
        .background(FoodSurface.canvas.ignoresSafeArea())
        .submitLabel(.return)
        .onSubmit(save)
        .scrollDismissesKeyboard(.interactively)
    }

    private var closeButton: some View {
        FoodIconButton(title: L("Закрыть"), icon: "xmark") { dismiss() }
            .disabled(model.saving)
            .accessibilityIdentifier("newProduct.close")
    }

    private var heading: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).expFont(.title2, weight: .semibold).accessibilityAddTraits(.isHeader)
                Text(L("Калорийность и БЖУ на 100 грамм")).expFont(.subheadline).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            if !large {
                Spacer(minLength: 8)
                closeButton
            }
        }
    }

    @ViewBuilder private var identityFields: some View {
        labeledField(L("Название")) {
            TextField(L("Название"), text: Binding(
                get: { model.form.name },
                set: { model.form.name = ProductLimits.limitInput($0, maximumLength: ProductLimits.maxNameLength) }
            ), prompt: Text(L("Гречка варёная")), axis: large ? .vertical : .horizontal)
                .textInputAutocapitalization(.sentences)
                .focused($focusedField, equals: .name)
                .accessibilityLabel(L("Название"))
                .accessibilityIdentifier("newProduct.name")
                .id(EditorField.name)
        }
        labeledField(L("Бренд / производитель")) {
            TextField(L("Бренд"), text: Binding(
                get: { model.form.brand },
                set: { model.form.brand = ProductLimits.limitInput($0, maximumLength: ProductLimits.maxBrandLength) }
            ), prompt: Text(L("Необязательно")), axis: large ? .vertical : .horizontal)
                .focused($focusedField, equals: .brand)
                .accessibilityLabel(L("Бренд"))
                .id(EditorField.brand)
        }
        if model.form.copyOf == nil {
            labeledField(L("Штрихкод")) {
                HStack(spacing: 10) {
                    TextField(L("Штрихкод"), text: $model.form.barcode, prompt: Text(L("Необязательно")), axis: large ? .vertical : .horizontal)
                        .keyboardType(.numberPad)
                        .monospacedDigit()
                        .focused($focusedField, equals: .barcode)
                        .accessibilityLabel(L("Штрихкод"))
                        .accessibilityIdentifier("newProduct.barcode")
                        .id(EditorField.barcode)
                    if features.barcode {
                        Button(action: openBarcodeCamera) {
                            ExpSymbol("barcode.viewfinder", size: 20)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary)
                        .padding(.vertical, large ? 0 : -7)
                        .padding(.trailing, -10)
                        .disabled(model.saving || model.estimating)
                        .accessibilityLabel(L("Сканировать штрихкод или упаковку"))
                        .accessibilityIdentifier("newProduct.scanBarcode")
                    }
                }
            }
        }
    }

    @ViewBuilder private var estimateAction: some View {
        Button {
            guard account.aiSharingAllowed else { requestAI = true; return }
            Task { await model.estimate() }
        } label: {
            Group {
                if model.estimating { ProgressView(L("AI считает КБЖУ…")) }
                else { Label(L("Заполнить через AI"), fixedSymbol: "sparkles") }
            }
            .foodActionLabel(minHeight: 29)
        }
        .foodSecondaryAction()
        .tint(.primary)
        .disabled(model.form.cleanName.count < 2 || model.saving || model.estimating || ConnectionPresenter.shared.isOffline)

        .alert(L("Разрешить обработку с помощью ИИ?"), isPresented: $requestAI) {
            Button(L("Разрешить")) {
                account.setAISharing(true)
                Task { await model.estimate() }
            }
            Button(L("Не разрешать"), role: .cancel) {}
        } message: { Text(AccountSettings.aiDisclosure) }

        if let estimateNote = model.form.estimateNote { Text(estimateNote).expFont(.footnote).foregroundStyle(.secondary) }
    }

    private var nutritionFields: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(L("Пищевая ценность на 100 г"))
                .expFont(.subheadline, weight: .medium).foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: large ? 1 : 2),
                spacing: 10
            ) {
                ForEach(NutritionInput.allCases) { field in
                    labeledField(field.title) {
                        TextField(field.title, text: Binding(
                            get: { model.form.nutrition[field] ?? "" },
                            set: { model.form.updateNutrition(field, text: $0) }
                        ), prompt: Text("0"))
                        .keyboardType(.decimalPad).monospacedDigit()
                        .focused($focusedField, equals: .nutrition(field))
                        .accessibilityLabel(field.title)
                        .id(EditorField.nutrition(field))
                        .disabled(model.estimating || model.saving)
                    }
                }
            }
            Text(model.form.inferredField.map { L("Рассчитано автоматически: %@", $0.title) }
                 ?? L("Введи любые три значения, и четвёртое рассчитается автоматически."))
                .expFont(.footnote).foregroundStyle(.secondary)
            if let validation = model.form.nutritionValidationMessage {
                Text(validation).expFont(.footnote).foregroundStyle(.red)
            }
        }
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

    private func checkBarcode(_ code: String, label: LabelNutrition) {
        guard showsBarcodeCamera, barcodeTask == nil else { return }
        barcodeTask = Task {
            do {
                let match = try await model.resolveBarcode(code)
                try Task.checkCancellation()
                barcodeTask = nil
                if let match { showExistingProduct(match) }
                else { useBarcode(code); model.form.applyLabel(label) }
            } catch where !Task.isCancelled {
                barcodeTask = nil
                barcodeFailure = ConnectionRegion.inlineMessage(for: error)
            } catch {}
        }
    }

    private func useBarcode(_ code: String) {
        checkedCode = code
        model.form.barcode = code
        closeBarcodeCamera()
        showsBarcodeLookup = false
    }

    private func showExistingProduct(_ product: Product) {
        closeBarcodeCamera()
        showsBarcodeLookup = false
        if let id = model.form.editingID {
            if product.id == id, let code = product.barcode {
                checkedCode = code
                model.form.barcode = code
            } else {
                barcodeFailure = L("Этот штрихкод уже используется другим продуктом.")
            }
            return
        }
        if let onExistingSelected { onExistingSelected(product) }
        else { existingProduct = product }
    }

    private func existingProductPortion(_ product: Product) -> some View {
        let diary = PortionDiary(api: api, day: day)
        return FoodAmountForm(
            product: product,
            title: L("Порция"),
            buttonTitle: L("Добавить в дневник"),
            diary: diary,
            onBack: { existingProduct = nil },
            backToDraft: true,
            onClose: { existingProduct = nil }
        ) { product, grams, meal in
            try await diary.add(product, grams: grams, meal: meal)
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

    private func save() {
        Task {
            if let product = await model.save() { onSaved(product) }
        }
    }
}
