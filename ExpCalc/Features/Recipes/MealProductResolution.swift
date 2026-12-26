import Foundation

protocol MealProductLookup: Sendable {
    func resolveBarcode(_ barcode: String) async throws -> Product?
}

extension ProductRepository: MealProductLookup {}

func materializeMealProduct(_ product: Product, api: APIClient) async throws -> Product {
    try await materializeMealProduct(product, products: api.productRepository)
}

func materializeMealProduct(_ product: Product, products: any MealProductLookup) async throws -> Product {
    guard product.id.hasPrefix("catalog:") || product.catalog == true else { return product }
    guard let barcode = product.barcode, let resolved = try await products.resolveBarcode(barcode) else {
        throw MealEntryError.missingProduct
    }
    return resolved
}

enum MealEntryError: LocalizedError {
    case missingProduct
    case emptyRecording

    var errorDescription: String? {
        switch self {
        case .missingProduct: L("Не удалось открыть продукт из каталога.")
        case .emptyRecording: L("В записи не нашлось продуктов. Назови, что съел и сколько.")
        }
    }
}
