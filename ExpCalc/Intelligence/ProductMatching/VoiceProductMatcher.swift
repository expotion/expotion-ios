import Foundation

protocol VoiceCatalogReading: Sendable {
    func candidates(for query: String) async throws -> [Product]
    func servingDetails(id: String) async throws -> Product
}

enum VoiceProductMatcher {
    static let minimumQueryLength = 2
    static let candidateLimit = 6
    private static let maximumSuffixLength = 3

    // Keep catalog ranking. Automatically pick only a close prefix or a full phrase.
    static func bestMatch(_ products: [Product], query: String) -> Product? {
        guard let first = products.first else { return nil }
        let query = query.lowercased()
        let name = first.name.lowercased()
        let nearPrefix = name.hasPrefix(query) && name.count - query.count <= maximumSuffixLength
        let wholePhrase = " \(name) ".contains(" \(query) ")
        return nearPrefix || wholePhrase ? first : nil
    }
}
