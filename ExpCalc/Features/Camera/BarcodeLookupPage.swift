import ExpotionDesign
import SwiftUI

struct BarcodeLookupPage: View {
    @Environment(\.featureAccess) private var features
    @Environment(\.dynamicTypeSize) private var typeSize
    private let resolver: any BarcodeResolving
    let onBack: () -> Void
    let onSelect: (Product) -> Void
    let onMissing: (String) -> Void
    let onScan: () -> Void

    @FocusState private var focused: Bool
    @State private var model: BarcodeLookupModel
    @State private var focusedOnEntry = false

    init(
        api: APIClient,
        initialCode: String = "",
        onBack: @escaping () -> Void,
        onSelect: @escaping (Product) -> Void,
        onMissing: @escaping (String) -> Void,
        onScan: @escaping () -> Void
    ) {
        self.resolver = api.productRepository
        self.onBack = onBack
        self.onSelect = onSelect
        self.onMissing = onMissing
        self.onScan = onScan
        _model = State(initialValue: BarcodeLookupModel(initialCode: initialCode))
    }

    var body: some View {
        @Bindable var model = model
        let request = model.request
        ScrollView {
            VStack(spacing: 12) {
                if typeSize.isAccessibilitySize {
                    Text(L("Поиск по штрихкоду"))
                        .expFont(.title2, weight: .semibold)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    // The single-line editing field can only show part of a 14-digit code.
                    if let code = request.code {
                        Text(verbatim: code)
                            .expFont(.body)
                            .monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityHidden(true)
                    }
                }
                result(for: request)
            }
            .padding(.horizontal, 18)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 8) {
            FoodPageHeader(title: typeSize.isAccessibilitySize ? nil : L("Поиск по штрихкоду")) {
                FoodIconButton(title: L("Назад"), icon: "chevron.left") {
                    focused = false
                    model.selectingRequest = nil
                    onBack()
                }
                .accessibilityIdentifier("barcode.lookup.back")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            TrackerComposer(
                identifierPrefix: "barcode.lookup",
                fadesAtKeyboard: focused,
                showsQuickActions: false,
                select: { _ in
                    focused = false
                    onScan()
                }
            ) {
                TextField(L("Штрихкод"), text: $model.query)
                    .expFont(.body)
                    .keyboardType(.numberPad)
                    .monospacedDigit()
                    .focused($focused)
                    .padding(.vertical, 8)
                    .accessibilityLabel(L("Штрихкод"))
                    .speechSpellsOutCharacters()
                    .accessibilityIdentifier("barcode-input")
            }
            .disabled(model.selectingRequest != nil)
        }
        .background(ExpCalcStyle.canvas.ignoresSafeArea())
        .task {
            guard !focusedOnEntry else { return }
            await Task.yield()
            guard !Task.isCancelled else { return }
            focusedOnEntry = true
            focused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .connectionRestored)) { _ in
            model.connectionRestored()
        }
        .task(id: request) { await model.lookup(request, using: resolver) }
        .task(id: model.selectingRequest) {
            if let selection = model.selectingRequest,
               let product = await model.resolveSelection(selection, using: resolver) {
                onSelect(product)
            }
        }
    }

    @ViewBuilder
    private func result(for request: BarcodeLookupModel.Request) -> some View {
        if let code = request.code {
            if model.selectingRequest == request {
                ProgressView(L("Открываем продукт"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 45)
            } else if let response = model.response, response.request == request {
                switch response.outcome {
                case .found(let product):
                    Button {
                        focused = false
                        if product.catalog == true {
                            model.selectingRequest = request
                        } else {
                            onSelect(product)
                        }
                    } label: {
                        ProductNutritionRow(product: product)
                            .padding(13)
                            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: ExpCalcStyle.smallCardRadius))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("barcode.lookup.result")
                case .missing, .offline:
                    VStack(spacing: 12) {
                        if case .missing = response.outcome {
                            message(L("Товар с таким штрихкодом не найден"))
                        } else if !features.products {
                            message(L("Проверьте подключение и повторите поиск."))
                        }
                        if features.products {
                            lookupAction(L("Использовать штрихкод")) {
                                focused = false
                                onMissing(code)
                            }
                            .accessibilityIdentifier("barcode.lookup.useCode")
                        }
                    }
                    .padding(.vertical, 32)
                case .failed:
                    VStack(spacing: 12) {
                        message(L("Не удалось проверить штрихкод"))
                        lookupAction(L("Повторить поиск")) { model.retry() }
                    }
                    .padding(.vertical, 32)
                }
            } else {
                ProgressView(L("Ищем по штрихкоду"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 45)
            }
        } else {
            message(L("Введите от 8 до 14 цифр штрихкода"))
                .padding(.vertical, 45)
        }
    }

    private func lookupAction(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(minHeight: 44)
                .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
    }

    private func message(_ title: String) -> some View {
        Text(title)
            .expFont(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

}
