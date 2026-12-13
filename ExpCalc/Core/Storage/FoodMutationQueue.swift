import Foundation

/// Pending edits and local-to-remote mappings are committed as one v1 JSON snapshot.
struct FoodMutationQueue: Codable {
    struct Creation: Codable {
        let product: Product
        let draft: ProductDraft?
        var baseline: Set<String>?
    }
    struct Mutation: Codable {
        enum Kind: Codable { case insert, edit, remove }
        let kind: Kind
        let row: Entry
        var baseline: Set<String>?
    }

    var creations = [Creation]()
    var changes = [Mutation]()
    var products = [String: Product]()
    var ids = [String: String]()

    @discardableResult
    mutating func replaceProduct(_ product: Product) -> Bool {
        var changed = false
        for key in Array(products.keys) where products[key]?.id == product.id {
            products[key] = product
            changed = true
        }
        for index in changes.indices where changes[index].row.product.id == product.id {
            let op = changes[index]
            var row = op.row
            row.product = product
            changes[index] = Mutation(kind: op.kind, row: row, baseline: op.baseline)
            changed = true
        }
        return changed
    }

    func merged(_ rows: [Entry], from: String, to: String) -> [Entry] {
        var result = rows.filter { ids[$0.id] == nil }
        for change in changes where change.row.date >= from && change.row.date <= to {
            let item = change.row
            let id = ids[item.id] ?? item.id
            let index = result.firstIndex { $0.id == id }
            if let index { result.remove(at: index) }
            if change.kind != .remove {
                result.insert(Entry(id: id, grams: item.grams, date: item.date,
                                    product: products[item.product.id] ?? item.product,
                                    mealType: item.mealType, createdAt: item.createdAt), at: index ?? 0)
            }
        }
        return result
    }
}
