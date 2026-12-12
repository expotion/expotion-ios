import SwiftUI

enum BarcodeQuery {
    static func exactCode(_ raw: String) -> String? {
        let code = raw.filter { !$0.isWhitespace }
        guard (8...14).contains(code.utf8.count),
              code.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return code
    }

    static func lookup(_ code: String, api: APIClient) async throws -> Product? {
        guard let product = try await api.resolveBarcode(code) else { return nil }
        guard product.barcode == code else { throw APIError.invalidResponse }
        return product
    }
}

struct BarcodeLoadingIndicator: View {
    var body: some View {
        ProgressView()
            .controlSize(.large)
            .tint(.white)
            .padding(14)
            .background(.black.opacity(0.8), in: .circle)
            .glassEffect(.regular.tint(.black.opacity(0.45)), in: .circle)
            .environment(\.colorScheme, .dark)
            .accessibilityLabel("Поиск продукта по штрихкоду")
    }
}

struct BarcodeCameraOverlay: View {
    let onCode: (String, LabelNutrition) -> Void
    let onNutrition: (LabelNutrition) -> Void
    let onName: ((String) -> Void)?
    var ignoredCode: String? = nil
    @State private var scan = PackageScan()
    let onBack: () -> Void
    let onManual: () -> Void
    var resolving = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let width = max(0, min(620, geometry.size.width - 24))
            let height = min(geometry.size.height * 0.62, width * 4 / 3)
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.22)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onBack)
                    .accessibilityHidden(true)
                    .transition(.opacity)
                BarcodeCaptureView(
                    onCode: { onCode($0, scan.nutrition) }, onBack: onBack, onManual: onManual,
                    resolving: resolving, onLines: { lines in
                        guard !resolving else { return }
                        scan.receive(lines)
                    }, ignoredCode: ignoredCode
                )
                    .frame(width: width, height: height)
                    .overlay(alignment: .bottom) {
                        if !resolving, scan.nutrition.hasValues || (onName != nil && !scan.names.isEmpty) {
                            PackageReadout(scan: scan, apply: onNutrition, selectName: onName)
                                .padding(.horizontal, 12)
                                .padding(.bottom, height > 270 ? 68 : 8)
                        }
                    }
                    #if DEBUG && targetEnvironment(simulator)
                    .onAppear {
                        if ProcessInfo.processInfo.arguments.contains("-labelFixture") {
                            let lines = ["На 100 г", "Калорийность 245 ккал", "Белки 10 г", "Жиры 5 г", "Углеводы 40 г"]
                            scan.receive(lines)
                            scan.receive(lines)
                        }
                    }
                    #endif
                    .clipShape(.rect(cornerRadius: 28))
                    .shadow(color: .black.opacity(0.24), radius: 22, y: 7)
                    .padding(.bottom, 8)
                    .accessibilityAddTraits(.isModal)
                    .accessibilityAction(.escape, onBack)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
    }
}

struct BarcodeLookupPage: View {
    let api: APIClient
    let onBack: () -> Void
    let onSelect: (Product) -> Void
    let onMissing: (String) -> Void
    let onScan: () -> Void

    @FocusState private var focused: Bool
    @State private var query: String
    @State private var focusedOnEntry = false
    @State private var retry = 0
    @State private var response: Response?
    @State private var selectingRequest: Request?

    init(
        api: APIClient,
        initialCode: String = "",
        onBack: @escaping () -> Void,
        onSelect: @escaping (Product) -> Void,
        onMissing: @escaping (String) -> Void,
        onScan: @escaping () -> Void
    ) {
        self.api = api
        self.onBack = onBack
        self.onSelect = onSelect
        self.onMissing = onMissing
        self.onScan = onScan
        _query = State(initialValue: initialCode)
    }

    var body: some View {
        let request = request
        ScrollView {
            result(for: request)
                .padding(.horizontal, 18)
        }
        .scrollDismissesKeyboard(.interactively)
        .contentMargins(.bottom, ExpCalcStyle.composerScrollInset, for: .scrollContent)
        .safeAreaInset(edge: .top, spacing: 8) {
            FoodPageHeader(title: "Поиск по штрихкоду") {
                FoodIconButton(title: "Назад", icon: "chevron.left") {
                    focused = false
                    selectingRequest = nil
                    onBack()
                }
                .accessibilityIdentifier("barcode.lookup.back")
            }
        }
        .overlay(alignment: .bottom) {
            TrackerComposer(
                identifierPrefix: "barcode.lookup",
                fadesAtKeyboard: focused,
                showsQuickActions: false,
                select: { _ in
                    focused = false
                    onScan()
                }
            ) {
                TextField("Штрихкод", text: $query)
                    .expFont(.body)
                    .keyboardType(.numberPad)
                    .monospacedDigit()
                    .focused($focused)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("barcode-input")
            }
            .disabled(selectingRequest != nil)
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
            // Do not replay a POST whose response may have been lost.
            if response?.request == request, case .offline(retryWhenConnected: true)? = response?.outcome {
                retry += 1
            }
        }
        .task(id: request) { await lookup(request) }
        .task(id: selectingRequest) {
            if let selectingRequest { await resolveSelection(selectingRequest) }
        }
    }

    private var request: Request { Request(code: BarcodeQuery.exactCode(query), retry: retry) }

    @ViewBuilder
    private func result(for request: Request) -> some View {
        if let code = request.code {
            if selectingRequest == request {
                ProgressView("Открываем продукт")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 45)
            } else if let response, response.request == request {
                switch response.outcome {
                case .found(let product):
                    Button {
                        focused = false
                        if product.catalog == true {
                            selectingRequest = request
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
                            message("Товар с таким штрихкодом не найден")
                        }
                        Button("Использовать штрихкод") {
                            focused = false
                            onMissing(code)
                        }
                        .buttonStyle(.glass)
                        .tint(.primary)
                        .accessibilityIdentifier("barcode.lookup.useCode")
                    }
                    .padding(.vertical, 32)
                case .failed:
                    VStack(spacing: 12) {
                        message("Не удалось проверить штрихкод")
                        Button("Повторить поиск") { retry += 1 }
                            .buttonStyle(.glass)
                            .tint(.primary)
                    }
                    .padding(.vertical, 32)
                }
            } else {
                ProgressView("Ищем по штрихкоду")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 45)
            }
        } else {
            message("Введите от 8 до 14 цифр штрихкода")
                .padding(.vertical, 45)
        }
    }

    private func message(_ title: String) -> some View {
        Text(title)
            .expFont(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    private func lookup(_ request: Request) async {
        guard let code = request.code else { return }
        do {
            try await Task.sleep(for: .milliseconds(280))
            let product = try await BarcodeQuery.lookup(code, api: api)
            try Task.checkCancellation()
            guard self.request == request else { return }
            response = Response(request: request, outcome: product.map(Outcome.found) ?? .missing)
        } catch where !Task.isCancelled {
            guard self.request == request else { return }
            let outcome: Outcome = ConnectionRegion.needsCheck(error)
                ? .offline(retryWhenConnected: (error as? APIError) == .noReadyRoute)
                : .failed
            response = Response(request: request, outcome: outcome)
        } catch {}
    }

    private func resolveSelection(_ request: Request) async {
        guard let code = request.code else { return }
        defer {
            if selectingRequest == request { selectingRequest = nil }
        }
        do {
            let resolved = try await api.resolveBarcode(code)
            try Task.checkCancellation()
            guard self.request == request, selectingRequest == request else { return }
            if let resolved {
                onSelect(resolved)
            } else {
                response = Response(request: request, outcome: .missing)
            }
        } catch where !Task.isCancelled {
            guard self.request == request, selectingRequest == request, !ConnectionRegion.needsCheck(error) else { return }
            response = Response(request: request, outcome: .failed)
        } catch {}
    }

    private struct Request: Equatable {
        let code: String?
        let retry: Int
    }

    private struct Response {
        let request: Request
        let outcome: Outcome
    }

    private enum Outcome {
        case found(Product)
        case missing
        case offline(retryWhenConnected: Bool)
        case failed
    }
}
