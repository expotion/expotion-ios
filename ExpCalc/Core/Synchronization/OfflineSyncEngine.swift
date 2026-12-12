import Foundation

enum OfflineSyncPolicy {
    static let submissionTimeout = HTTPPolicy.requestTimeout
    static let replayTimeout: TimeInterval = 15
    // Starting day plus the next six covers every weekly recurrence.
    static let routineLookaheadDays = 6
}

/// The store owns the per-account lock. Keep reconciliation on that actor and
/// reread its queue after each suspension to retain concurrent local edits.
enum OfflineSyncEngine {
    static func run(on store: isolated OfflineStore, api: some SyncScope) async {
        let count = await store.pendingCount(api: api)
        guard count > 0 else { return }
        let remote = api.onlineOnly
        do {
            while let next = try store.read(api).creations.first {
                try Task.checkCancellation()
                let p = try await publish(next, on: store, api: remote)
                var q = try store.read(api)
                q.products[next.product.id] = p
                q.creations.removeFirst()
                try store.save(q, api)
                await LocalCatalog.shared.replace(id: next.product.id, with: p, api: api)
            }
        } catch { /* Leave unacknowledged writes in the durable queue. */ }
        if !Task.isCancelled { await OfflineRecipes.shared.sync(api: api) }
        do {
            while let op = try store.read(api).changes.first {
                try Task.checkCancellation()
                try await publish(op, on: store, api: remote)
            }
        } catch { /* Retry after connectivity returns. */ }
        if !Task.isCancelled { await OfflineMetrics.shared.sync(api: api) }
        if await store.pendingCount(api: api) != count {
            await MainActor.run { NotificationCenter.default.post(name: .offlineSyncFinished, object: nil) }
        }
    }

    private static func publish(_ creation: FoodMutationQueue.Creation, on store: isolated OfflineStore, api: some FoodSyncScope) async throws -> Product {
        guard var draft = creation.draft else {
            guard let code = creation.product.barcode, let resolved = try await api.productRepository.resolveBarcode(code) else {
                throw APIError.invalidResponse
            }
            return resolved
        }
        if let source = draft.copyOf, source.hasPrefix("offline:") {
            draft.copyOf = try store.read(api).products[source]?.id
        }
        // Persist the pre-write snapshot. A response can be lost after the server commits.
        let matches = try await api.productRepository.searchProducts(query: draft.name, limit: CatalogCachePolicy.searchResultLimit).filter {
            $0.name == draft.name && $0.brand == draft.brand && $0.caloriesPer100g == draft.caloriesPer100g &&
            $0.proteinPer100g == draft.proteinPer100g && $0.fatPer100g == draft.fatPer100g &&
            $0.carbsPer100g == draft.carbsPer100g && $0.barcode == draft.barcode && $0.catalog != true
        }
        if let baseline = creation.baseline {
            if let result = matches.first(where: { !baseline.contains($0.id) }) { return result }
        } else {
            var q = try store.read(api)
            q.creations[0].baseline = Set(matches.map(\.id))
            try store.save(q, api)
        }
        return try await api.productRepository.createProduct(draft)
    }

    private static func publish(_ op: FoodMutationQueue.Mutation, on store: isolated OfflineStore, api: some FoodSyncScope) async throws {
        let row = op.row
        let q = try store.read(api)
        let id = q.ids[row.id] ?? row.id
        var productID = q.products[row.product.id]?.id ?? row.product.id
        if productID.hasPrefix("offline-recipe:") {
            guard let mapped = await OfflineRecipes.shared.remoteID(productID, api: api) else { throw APIError.invalidRequest }
            productID = mapped
        }
        guard !productID.hasPrefix("offline:") else { throw APIError.invalidRequest }
        let saved: Entry?
        switch op.kind {
        case .insert:
            let existing = try await api.diaryRepository.entries(date: row.date)
            if let baseline = op.baseline, let match = existing.first(where: {
                !baseline.contains($0.id) && $0.product.id == productID && $0.grams == row.grams &&
                ($0.mealType == nil || $0.mealType == row.mealType)
            }) {
                saved = match
            } else {
                if op.baseline == nil {
                    var current = try store.read(api)
                    current.changes[0].baseline = Set(existing.map(\.id))
                    try store.save(current, api)
                }
                saved = try await api.diaryRepository.addEntry(productID: productID, grams: row.grams, date: row.date, meal: row.mealType ?? .breakfast)
            }
        case .edit:
            saved = try await api.diaryRepository.updateEntry(id: id, grams: row.grams, productID: productID, mealType: row.mealType)
        case .remove:
            do { try await api.diaryRepository.deleteEntry(id: id, date: row.date) }
            catch APIError.failed(status: 404, message: _) { }
            saved = nil
        }
        var current = try store.read(api)
        if let saved, op.kind == .insert { current.ids[row.id] = saved.id }
        current.changes.removeFirst()
        try store.save(current, api)
        if row.id != saved?.id { await api.diary.change(row.date, id: row.id, entry: nil) }
        if let saved { await LocalCatalog.shared.storeEntries([saved], api: api) }
    }
}
