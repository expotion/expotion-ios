import Foundation

protocol BarcodeResolving: Sendable {
    func resolveBarcode(_ barcode: String) async throws -> Product?
}

extension ProductRepository: BarcodeResolving {}

enum BarcodeQuery {
    static let digitCount = 8...14

    static func exactCode(_ raw: String) -> String? {
        let code = raw.filter { !$0.isWhitespace }
        guard digitCount.contains(code.utf8.count),
              code.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return code
    }

    static func lookup(_ code: String, api: APIClient) async throws -> Product? {
        try await lookup(code, api: api.productRepository)
    }

    static func lookup(_ code: String, api: any BarcodeResolving) async throws -> Product? {
        guard let product = try await api.resolveBarcode(code) else { return nil }
        guard product.barcode == code else { throw APIError.invalidResponse }
        return product
    }
}
