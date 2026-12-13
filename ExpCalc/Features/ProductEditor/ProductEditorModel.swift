import Observation

protocol ProductDraftSaving: Sendable {
    func createProduct(_ draft: ProductDraft) async throws -> Product
    func updateProduct(id: String, draft: ProductDraft) async throws -> Product
}

protocol ProductNutritionEstimating: Sendable {
    func estimateProduct(name: String, brand: String?) async throws -> ProductEstimate
}

extension ProductRepository: ProductDraftSaving, ProductNutritionEstimating {}

@MainActor
@Observable
final class ProductEditorModel {
    var form: ProductEditorForm
    private(set) var saving = false
    private(set) var estimating = false
    private(set) var failure: String?
    private let writer: any ProductDraftSaving
    private let estimator: any ProductNutritionEstimating

    private let resolver: any BarcodeResolving

    init(
        form: ProductEditorForm,
        writer: any ProductDraftSaving,
        estimator: any ProductNutritionEstimating,
        resolver: any BarcodeResolving
    ) {
        self.form = form
        self.writer = writer
        self.estimator = estimator
        self.resolver = resolver
    }

    func resolveBarcode(_ code: String) async throws -> Product? {
        let product = try await resolver.resolveBarcode(code)
        try Task.checkCancellation()
        return product
    }

    func estimate() async {
        guard !estimating, !saving else { return }
        estimating = true
        failure = nil
        defer { estimating = false }
        let name = form.cleanName
        let brand = form.cleanBrand
        do {
            let result = try await estimator.estimateProduct(name: name, brand: brand)
            guard name == form.cleanName, brand == form.cleanBrand else { return }
            form.applyEstimate(result)
        } catch { failure = ConnectionRegion.inlineMessage(for: error) }
    }

    func save() async -> Product? {
        guard let draft = form.draft, !saving, !estimating else { return nil }
        saving = true
        failure = nil
        defer { saving = false }
        do {
            if let id = form.editingID {
                return try await writer.updateProduct(id: id, draft: draft)
            }
            return try await writer.createProduct(draft)
        } catch {
            failure = ConnectionRegion.inlineMessage(for: error)
            return nil
        }
    }
}
