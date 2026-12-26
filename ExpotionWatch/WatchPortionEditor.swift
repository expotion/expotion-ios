import SwiftUI

/// The sheet owns the draft. Going back to the search list never commits a choice.
struct WatchPortionEditor: View {
    let row: WatchFood
    let canRemove: Bool
    let model: WatchVoiceModel
    @Environment(\.dismiss) private var dismiss
    @State private var searching: Bool
    @State private var query: String
    @State private var selected: WatchChoice?
    @State private var selectedQuery: String?
    @State private var editedGrams: Double?

    init(row: WatchFood, canRemove: Bool, model: WatchVoiceModel) {
        self.row = row
        self.canRemove = canRemove
        self.model = model
        _searching = State(initialValue: row.kcalPer100 == nil)
        _query = State(initialValue: row.query ?? row.name)
        _editedGrams = State(initialValue: model.editedWeight(for: row))
    }

    var body: some View {
        NavigationStack {
            Group {
                if searching { search } else { portion }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if searching && (row.kcalPer100 != nil || selected != nil) {
                        Button { searching = false } label: { Image(systemName: "chevron.left") }
                            .accessibilityLabel("Назад")
                            .tint(Color(white: 0.26))
                    } else {
                        Button(role: .cancel) { dismiss() } label: { Image(systemName: "xmark") }
                            .accessibilityLabel("Отменить")
                            .tint(Color(white: 0.26))
                    }
                }
            }
        }
        .privacySensitive()
    }

    private var search: some View {
        WatchProductSearch(rowID: row.id, query: $query, model: model) { choice in
            selected = choice
            selectedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
            searching = false
        }
        .navigationTitle("Поиск")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var portion: some View {
        let removal: (() -> Void)? = canRemove && row.kcalPer100 != nil ? { remove() } : nil
        let input = WatchPortionInput(row: row, choice: selected, model: model, editedGrams: $editedGrams,
                                      changeProduct: { searching = true },
                                      remove: removal, commit: { apply($0) })
        return input
            .id(selected?.id ?? row.id)
            .navigationTitle("Порция")
            .navigationBarTitleDisplayMode(.inline)
    }

    private func apply(_ grams: Double) {
        if let selected {
            model.apply(selected, grams: grams, for: row.id, query: selectedQuery,
                        weightWasEdited: editedGrams != nil)
        } else if editedGrams != nil || row.grams == nil {
            model.setWeight(grams, for: row.id)
        }
        dismiss()
    }

    private func remove() {
        model.remove(row.id)
        dismiss()
    }
}

private struct WatchProductSearch: View {
    let rowID: UUID
    @Binding var query: String
    let model: WatchVoiceModel
    let select: (WatchChoice) -> Void

    private struct Request: Equatable {
        let term: String
        let attempt: Int

        var valid: Bool {
            (WatchWire.minimumQueryLength...WatchWire.maximumQueryLength).contains(term.count)
        }
    }

    @State private var attempt = 0
    @State private var completed: Request?
    @State private var matches: [WatchChoice]?

    private var request: Request {
        Request(term: query.trimmingCharacters(in: .whitespacesAndNewlines), attempt: attempt)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                TextField("Название продукта", text: $query)
                    .accessibilityIdentifier("watch.voice.query")
                if !request.valid {
                    Text(request.term.count < WatchWire.minimumQueryLength ? "Уточни название" : "Сократи запрос")
                        .foregroundStyle(.secondary)
                } else if completed != request {
                    ProgressView("Ищем продукты…")
                } else if let matches {
                    if matches.isEmpty {
                        Text("Ничего не найдено. Измени запрос.").foregroundStyle(.secondary)
                    }
                    ForEach(matches) { choice in
                        Button { select(choice) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(choice.name).fontWeight(.medium)
                                if let brand = choice.brand, !brand.isEmpty {
                                    Text(brand).font(.caption2).foregroundStyle(.secondary)
                                }
                                Text("\(calorieText(choice.kcalPer100)) ккал / 100 г")
                                    .font(.caption2).foregroundStyle(Color.watchMint)
                            }
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 16))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("watch.voice.choice")
                    }
                } else {
                    Text("Не удалось загрузить продукты. Проверь связь с iPhone.")
                    Button("Повторить") { attempt += 1 }
                }
            }
            .font(.footnote)
        }
        .scrollBounceBehavior(.basedOnSize)
        .task(id: request) { await load(request) }
    }

    private func load(_ key: Request) async {
        guard key.valid, completed != key else { return }
        let result: [WatchChoice]?
        do {
            try await Task.sleep(for: .milliseconds(300))
            result = try await model.search(rowID: rowID, query: key.term)
        } catch {
            result = nil
        }
        guard !Task.isCancelled, request == key else { return }
        matches = result
        completed = key
    }
}

private struct WatchPortionInput: View {
    let row: WatchFood
    let choice: WatchChoice?
    let model: WatchVoiceModel
    @Binding var editedGrams: Double?
    let changeProduct: () -> Void
    let remove: (() -> Void)?
    let commit: (Double) -> Void

    @State private var details: WatchChoice?
    @State private var attempt = 0
    @State private var unavailable = false
    @State private var choosingUnit = false
    @State private var serving: WatchServing?
    @FocusState private var hasCrown: Bool

    private var explicitGrams: Double? {
        WatchPortionScale.resolvedWeight(edited: editedGrams, original: row, choice: choice, details: details)
    }

    private var grams: Double { explicitGrams ?? 100 }

    private var servings: [WatchServing] {
        (details?.servings ?? []).filter { WatchPortionScale.limits.contains($0.grams) }
    }

    private var scale: WatchPortionScale { WatchPortionScale(serving) }
    private var count: Double { scale.count(for: grams) }
    private var calories: String {
        let kcal = details?.kcalPer100 ?? choice?.kcalPer100 ?? row.kcalPer100 ?? 0
        return calorieText(kcal * grams / 100)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 5) {
                Button(action: changeProduct) {
                    HStack(spacing: 5) {
                        Text(choice?.name ?? row.name)
                            .font(.footnote.weight(.medium))
                            .fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "magnifyingglass").foregroundStyle(Color.watchMint)
                    }
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Сменить продукт")
                .accessibilityIdentifier("watch.voice.changeProduct")
                quantity
                if !servings.isEmpty {
                    unitPicker
                }
                Group {
                    if serving == nil {
                        Text("\(calories) ккал")
                    } else {
                        Text("\(weightText(grams)) г · \(calories) ккал")
                    }
                }
                .font(.footnote.monospacedDigit()).foregroundStyle(Color.watchMint)
                if unavailable {
                    Text("Не удалось загрузить порции. Можно указать вес в граммах.")
                        .font(.caption2).foregroundStyle(.secondary)
                    Button("Повторить") { attempt += 1 }
                } else if details == nil {
                    ProgressView("Загружаем порции…").font(.caption2)
                }
                if let remove {
                    Button("Убрать", role: .destructive, action: remove)
                        .buttonStyle(.plain)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
            }
            .multilineTextAlignment(.center)
        }
        .scrollBounceBehavior(.basedOnSize)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button { commit(grams) } label: { Image(systemName: "checkmark") }
                    .accessibilityLabel("Готово")
                    .accessibilityIdentifier("watch.voice.portionDone")
                    .disabled(!WatchPortionScale.limits.contains(grams))
                    .tint(.watchGreen)
            }
        }
        .task(id: attempt) { await loadDetails(attempt) }
    }

    private var unitPicker: some View {
        Button {
            choosingUnit = true
        } label: {
            HStack(spacing: 5) {
                if let serving {
                    Text("\(serving.name) · \(weightText(serving.grams)) г")
                } else {
                    Text("Граммы")
                }
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            .font(.footnote)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(.white.opacity(0.13), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Выбрать порцию")
        .accessibilityIdentifier("watch.voice.unit")
        .confirmationDialog("Выбрать порцию", isPresented: $choosingUnit) {
            Button("Граммы") { select(nil) }
            ForEach(servings, id: \.self) { unit in
                Button { select(unit) } label: {
                    Text("\(unit.name) · \(weightText(unit.grams)) г")
                }
            }
        }
    }

    private var quantity: some View {
        HStack(spacing: 2) {
            adjustButton(-1)
            Group {
                if serving == nil {
                    Text("\(weightText(grams)) г")
                } else {
                    Text("× \(weightText(count))")
                }
            }
            .font(.title3.bold().monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity, minHeight: 42)
            .focusable()
            .focused($hasCrown)
            .digitalCrownRotation(detent: Binding(get: { count }, set: setCount),
                                  from: scale.lower, through: scale.upper, by: scale.step)
            .accessibilityLabel(serving == nil ? "Вес порции" : "Количество порций")
            .accessibilityValue(serving == nil ? Text("\(weightText(grams)) г") : Text(weightText(count)))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: setCount(count + scale.step)
                case .decrement: setCount(count - scale.step)
                @unknown default: break
                }
            }
            adjustButton(1)
        }
        .defaultFocus($hasCrown, true)
        .onAppear { hasCrown = true }
    }

    private func adjustButton(_ direction: Double) -> some View {
        Button {
            setCount(count + direction * scale.step)
            hasCrown = true
        } label: {
            Image(systemName: direction > 0 ? "plus" : "minus")
                .frame(width: 38, height: 38)
                .background(.white.opacity(0.14), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(adjustLabel(increasing: direction > 0))
        .disabled(direction > 0 ? count >= scale.upper : count <= scale.lower)
    }

    private func adjustLabel(increasing: Bool) -> LocalizedStringKey {
        if serving == nil { return increasing ? "Добавить грамм" : "Убрать грамм" }
        return increasing ? "Добавить полпорции" : "Убрать полпорции"
    }

    private func setCount(_ value: Double) {
        editedGrams = scale.grams(for: value)
    }

    private func select(_ unit: WatchServing?) {
        guard unit != serving else { return }
        let previous = explicitGrams
        serving = unit
        if let unit {
            editedGrams = WatchPortionScale(unit).startingGrams(previous: previous)
        } else {
            editedGrams = previous
        }
        hasCrown = true
    }

    private func loadDetails(_ key: Int) async {
        guard details == nil else { return }
        unavailable = false
        do {
            let reply = try await model.details(rowID: row.id, choiceID: choice?.id ?? row.choiceID)
            guard !Task.isCancelled, key == attempt else { return }
            details = reply
        } catch {
            if !Task.isCancelled, key == attempt { unavailable = true }
        }
    }
}
