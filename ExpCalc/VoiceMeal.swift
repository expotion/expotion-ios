import SwiftUI

struct VoiceMealEditorView: View {
    private static let recordingDetent = PresentationDetent.height(220)
    let api: APIClient
    let day: String
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var chosenMeal: MealType?
    @State private var transcript = ""
    @State private var reviewing = false
    @State private var detent = Self.recordingDetent
    @State private var rows: [VoiceRow] = []
    @State private var selecting: Selection?
    @State private var saving = false
    @State private var error: String?

    private struct VoiceRow: Identifiable {
        let id = UUID()
        var name: String
        var grams: String
        let cookingMethod: String?
        var product: Product?
        var candidates: [Product] = []
        var searchedName: String?
        var useEstimate = false
        var saved = false
        var error: String?

        var weight: Double? {
            guard let value = Double(grams.replacingOccurrences(of: ",", with: ".")),
                  value.isFinite, value > 0, value <= 100_000 else { return nil }
            return value
        }

        var query: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private struct Selection: Identifiable {
        let id: UUID
        let query: String
        let candidates: [Product]
    }

    private var pendingRows: [VoiceRow] { rows.filter { !$0.saved } }
    private var canSave: Bool {
        !pendingRows.isEmpty && pendingRows.allSatisfy { $0.weight != nil && !$0.query.isEmpty } && !saving
    }

    var body: some View {
        Group {
            if reviewing {
                MealPopup(title: "Голосовая запись", subtitle: "Проверь и сохрани", close: {
                    if !saving { close() }
                }) {
                    review
                        .submitLabel(.return)
                        .onSubmit { Task { await save() } }
                }
            } else {
                VStack(spacing: 10) {
                    HStack {
                        Text("Запись голосом")
                            .expFont(.title2, weight: .semibold)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 8)
                        ExpIconButton(title: "Закрыть", icon: "xmark", action: close)
                    }
                    VoiceCaptureView(onRecording: recognize)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 8)
            }
        }
        .presentationDetents([Self.recordingDetent, .large], selection: $detent)
        .task(id: typeSize) {
            if reviewing || typeSize.isAccessibilitySize { detent = .large }
        }
        .onChange(of: reviewing) { _, reviewing in
            detent = reviewing || typeSize.isAccessibilitySize ? .large : Self.recordingDetent
        }
        .sheet(item: $selecting) { selection in
            MealProductPicker(api: api, initialQuery: selection.query, initialProducts: selection.candidates) { product in
                guard let index = rows.firstIndex(where: { $0.id == selection.id }) else { return }
                rows[index].product = product
                rows[index].useEstimate = false
                rows[index].error = nil
            }
        }
        .interactiveDismissDisabled(saving || rows.contains { $0.saved })
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !transcript.isEmpty {
                Text("«\(transcript)»").expFont(.subheadline).italic().foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .mealCard()
            }
            MealPicker(selection: $chosenMeal, initial: api.selectedMeal)
                .disabled(saving || rows.contains(where: { $0.saved }))
            ForEach($rows) { $row in
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        TextField("Название продукта", text: $row.name)
                            .accessibilityLabel("Название продукта")
                            .expInputSurface()
                            .onChange(of: row.name) {
                                row.product = nil
                                row.useEstimate = false
                                row.candidates = []
                                row.searchedName = nil
                                row.error = nil
                            }
                        HStack(spacing: 4) {
                            TextField("0", text: $row.grams)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel("Вес в граммах")
                                .frame(width: 38)
                            Text("г").foregroundStyle(.secondary)
                        }
                        .expInputSurface()
                        if !row.saved {
                            ExpIconButton(title: "Убрать продукт", icon: "xmark", size: 40, role: .destructive) {
                                let id = row.id
                                rows.removeAll { $0.id == id }
                            }
                        }
                    }
                    if let method = row.cookingMethod, !method.isEmpty {
                        Text(method).expFont(.caption).foregroundStyle(.secondary)
                    }
                    Button {
                        selecting = Selection(id: row.id, query: row.query, candidates: row.candidates)
                    } label: {
                        HStack {
                            Text(row.product?.name ?? "Выбрать из каталога")
                            Spacer()
                            Image(systemName: "chevron.down").font(.caption)
                        }
                        .expFont(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    if row.product != nil && !row.saved {
                        Button("Создать продукт с ИИ", systemImage: "sparkles") {
                            row.useEstimate = true
                            row.product = nil
                        }
                        .expFont(.caption)
                    }
                    if row.product == nil && !row.saved {
                        Text("При сохранении ИИ оценит КБЖУ и создаст продукт.")
                            .expFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if row.saved {
                        Label("Сохранено", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else if let message = row.error {
                        Label(message, systemImage: "exclamationmark.circle").foregroundStyle(.red)
                    }
                }
                .mealCard()
                .disabled(saving || row.saved)
                .task(id: row.query) {
                    await loadCandidates(id: row.id, query: row.query)
                }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red)
            }
            if rows.isEmpty {
                Text("Все строки удалены.").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
            ViewThatFits(in: .horizontal) {
                HStack { reviewActions }
                VStack { reviewActions }
            }
        }
    }

    @ViewBuilder
    private var reviewActions: some View {
        Button {
            rows = []
            transcript = ""
            error = nil
            reviewing = false
        } label: {
            Text("Записать ещё раз").frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.glass)
        .tint(.primary)
        .disabled(saving || rows.contains { $0.saved })
        Button {
            Task { await save() }
        } label: {
            Text(saving ? "Сохраняю…" : "Сохранить")
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.glassProminent)
        .tint(.primary)
        .disabled(!canSave)
    }

    private func recognize(_ data: Data, _ mimeType: String) async throws {
        let response = try await api.parseVoiceMeal(audio: data, mimeType: mimeType)
        try Task.checkCancellation()
        guard !response.items.isEmpty else { throw MealEntryError.emptyRecording }
        transcript = response.transcript
        rows = response.items.map {
            VoiceRow(name: $0.name, grams: $0.grams.formatted(.number.grouping(.never).precision(.fractionLength(0...2))),
                     cookingMethod: $0.cookingMethod)
        }
        reviewing = true
    }

    private func loadCandidates(id: UUID, query: String) async {
        guard query.count >= 2, let row = rows.first(where: { $0.id == id }),
              !row.saved, row.product == nil, row.searchedName != query else { return }
        do {
            try await Task.sleep(for: .milliseconds(220))
            let products = try await api.searchProducts(query: query, limit: 6)
            try Task.checkCancellation()
            guard let index = rows.firstIndex(where: { $0.id == id }), rows[index].query == query else { return }
            rows[index].candidates = products
            rows[index].searchedName = query
            if rows[index].product == nil && !rows[index].useEstimate {
                rows[index].product = bestMatch(products, query: query)
            }
        } catch {
            // Review remains available if the automatic catalog lookup fails.
        }
    }

    private func bestMatch(_ products: [Product], query: String) -> Product? {
        guard let first = products.first else { return nil }
        let query = query.lowercased()
        let name = first.name.lowercased()
        let nearPrefix = name.hasPrefix(query) && name.count - query.count <= 3
        let wholePhrase = " \(name) ".contains(" \(query) ")
        return nearPrefix || wholePhrase ? first : nil
    }

    private func save() async {
        guard canSave else { return }
        saving = true
        error = nil
        defer { saving = false }
        let meal = chosenMeal ?? api.selectedMeal ?? MealType.inferred(at: .now)
        chosenMeal = meal
        for row in pendingRows {
            guard let index = rows.firstIndex(where: { $0.id == row.id }), let weight = row.weight else { continue }
            rows[index].error = nil
            do {
                let product: Product
                if let match = rows[index].product {
                    product = try await materializeMealProduct(match, api: api)
                } else {
                    let estimate = try await api.estimateProduct(name: row.query, brand: nil)
                    product = try await api.createProduct(ProductDraft(
                        name: estimate.name, brand: estimate.brand, barcode: nil,
                        caloriesPer100g: estimate.caloriesPer100g, proteinPer100g: estimate.proteinPer100g,
                        fatPer100g: estimate.fatPer100g, carbsPer100g: estimate.carbsPer100g
                    ))
                }
                rows[index].product = product
                _ = try await api.forMeal(meal).addEntry(productID: product.id, grams: weight, date: day)
                rows[index].saved = true
            } catch {
                rows[index].error = error.localizedDescription
            }
        }
        if pendingRows.isEmpty {
            close()
        } else {
            error = "Сохранено \(rows.count - pendingRows.count) из \(rows.count). Проверь ошибки и повтори."
        }
    }

    private func close() {
        if rows.contains(where: \.saved) { onSaved() }
        dismiss()
    }
}
