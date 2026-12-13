import Foundation

struct DiaryRepository: Sendable {
    let context: RepositoryContext

    func entries(date: String) async throws -> [Entry] {
        if context.replaying {
            let result: EntriesEnvelope = try await context.http.send("entries", query: [.init(name: "date", value: date)])
            return result.entries
        }
        return try await context.diary.entries(date) { [self] in
            #if DEBUG
            if context.session.baseURL.host == "fixture.invalid", ProcessInfo.processInfo.arguments.contains("-slowDiaryFixture") {
                try await Task.sleep(for: .seconds(7))
            }
            #endif
            let rows: [Entry]
            do {
                if await OfflineStore.shared.isOffline(api: context) { throw APIError.noReadyRoute }
                let result: EntriesEnvelope = try await context.http.send("entries", query: [.init(name: "date", value: date)])
                rows = try await context.diary.resolve(result.entries, supportsMealTypes: result.supportsMealTypes == true)
                await LocalCatalog.shared.storeEntries(rows, api: context)
            } catch {
                guard context.session.managedConnection, HTTPPolicy.needsCheck(error) else { throw error }
                rows = await context.diary.cachedEntries(date) ?? []
            }
            return try await OfflineStore.shared.merged(rows, from: date, to: date, api: context)
        }
    }

    func entries(from: String, to: String) async throws -> [Entry] {
        let result: EntriesEnvelope = try await context.http.send("entries", query: [
            .init(name: "dateFrom", value: from), .init(name: "dateTo", value: to),
        ])
        let rows = try await context.diary.resolve(result.entries, supportsMealTypes: result.supportsMealTypes == true)
        await LocalCatalog.shared.storeEntries(rows, api: context)
        return try await OfflineStore.shared.merged(rows, from: from, to: to, api: context)
    }

    func addEntry(productID: String, grams: Double, date: String, meal: MealType) async throws -> Entry {
        try await addEntry(productID: productID, grams: grams, date: date, meal: meal, voiceSampleID: nil)
    }

    func addEntry(productID: String, grams: Double, date: String, meal: MealType, voiceSampleID: UUID?) async throws -> Entry {
        guard grams.isFinite, grams > 0, !productID.hasPrefix("catalog:") else {
            throw APIError.invalidRequest
        }
        if !context.replaying, productID.hasPrefix("offline") { return try await OfflineStore.shared.insert(productID: productID, grams: grams, date: date, meal: meal, api: context) }
        return try await context.localFallback {
            let result: EntryEnvelope = try await context.http.sendJSON(
                "entries", method: "POST",
                body: NewEntry(productId: productID, grams: grams, date: date, mealType: meal,
                               voiceSampleId: voiceSampleID?.uuidString.lowercased())
            )
            let entry = await context.diary.record(result.entry, assigned: meal)
            await LocalCatalog.shared.storeEntries([entry], api: context)
            return entry
        } local: {
            try await OfflineStore.shared.insert(productID: productID, grams: grams, date: date, meal: meal, api: context)
        }
    }

    func moveEntry(_ entry: Entry, to meal: MealType) async throws -> Entry {
        if !context.replaying, entry.id.hasPrefix("offline:") { return try await OfflineStore.shared.edit(id: entry.id, grams: entry.grams, productID: nil, meal: meal, api: context) }
        return try await context.localFallback {
            // A cold start can show cached rows before the first GET confirms server support.
            if await context.diary.supportsMealTypes == nil {
                _ = try await entries(date: entry.date)
            }
            guard await context.diary.supportsMealTypes == true else {
                return try await context.diary.moveLocally(entry, to: meal)
            }
            let result: EntryEnvelope = try await context.http.sendJSON(
                "entries", method: "PATCH", body: ["id": entry.id, "mealType": meal.rawValue]
            )
            guard result.entry.id == entry.id, result.entry.mealType == meal else {
                throw APIError.invalidResponse
            }
            return await context.diary.record(result.entry)
        } local: {
            try await OfflineStore.shared.edit(id: entry.id, grams: entry.grams, productID: nil, meal: meal, api: context)
        }
    }

    func updateEntry(id: String, grams: Double, productID: String? = nil, mealType: MealType? = nil) async throws -> Entry {
        guard grams.isFinite, grams > 0, productID?.hasPrefix("catalog:") != true else {
            throw APIError.invalidRequest
        }
        if !context.replaying, id.hasPrefix("offline:") || productID?.hasPrefix("offline") == true { return try await OfflineStore.shared.edit(id: id, grams: grams, productID: productID, meal: mealType, api: context) }
        return try await context.localFallback {
            let result: EntryEnvelope = try await context.http.sendJSON(
                "entries", method: "PATCH", body: EntryEdit(id: id, grams: grams, productId: productID, mealType: mealType)
            )
            guard result.entry.id == id,
                  productID == nil || result.entry.product.id == productID else {
                throw APIError.invalidResponse
            }
            return await context.diary.record(result.entry, assigned: mealType)
        } local: {
            try await OfflineStore.shared.edit(id: id, grams: grams, productID: productID, meal: mealType, api: context)
        }
    }

    func deleteEntry(id: String, date: String) async throws {
        if !context.replaying, id.hasPrefix("offline:") { return try await OfflineStore.shared.remove(id: id, date: date, api: context) }
        return try await context.localFallback {
            try await context.http.delete("entries", id: id)
            await context.diary.change(date, id: id, entry: nil)
        } local: {
            try await OfflineStore.shared.remove(id: id, date: date, api: context)
        }
    }
}

private struct NewEntry: Encodable {
    let productId: String
    let grams: Double
    let date: String
    let mealType: MealType
    let voiceSampleId: String?
}
private struct EntryEdit: Encodable { let id: String; let grams: Double; let productId: String?; let mealType: MealType? }
private struct EntriesEnvelope: Decodable { let entries: [Entry]; let supportsMealTypes: Bool? }
private struct EntryEnvelope: Decodable { let entry: Entry }
