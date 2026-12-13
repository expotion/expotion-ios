import ExpotionDesign
import SwiftUI

struct VoiceMealEditorView: View {
    let api: APIClient
    let day: String
    let initialMeal: MealType?
    let onSaved: () -> Void
    var recordImmediately = false
    var onCollect: (([(Product, Double)], UUID?) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model: VoiceMealEditorModel
    @State private var selecting: Selection?

    init(api: APIClient, day: String, initialMeal: MealType? = nil, onSaved: @escaping () -> Void,
         recordImmediately: Bool = false, onCollect: (([(Product, Double)], UUID?) -> Void)? = nil) {
        self.api = api
        self.day = day
        self.initialMeal = initialMeal
        self.onSaved = onSaved
        self.recordImmediately = recordImmediately
        self.onCollect = onCollect
        let repository = VoiceMealRepository(api: api)
        _model = State(initialValue: VoiceMealEditorModel(
            extractor: api.voiceRemote, catalog: repository,
            writer: repository, initialMeal: initialMeal
        ))
    }

    private struct Selection: Identifiable {
        let id: UUID
        let query: String
        let candidates: [Product]
    }

    var body: some View {
        Group {
            if model.reviewing {
                MealPopup(title: onCollect == nil ? "Голосовая запись" : "Голос / Текст",
                          subtitle: onCollect == nil ? "Проверь и сохрани" : "Проверь продукты и порции", close: {
                    if !model.saving { close() }
                }) {
                    review
                        .submitLabel(.return)
                        .onSubmit { Task { await save() } }
                }
            } else if onCollect != nil && !recordImmediately && !model.usingVoice {
                input
            } else {
                VStack(spacing: 10) {
                    HStack {
                        Text("Запись голосом")
                            .expFont(.title2, weight: .semibold)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 8)
                        ExpIconButton(title: "Закрыть", icon: "xmark", action: close)
                    }
                    if model.hasRecording {
                        liveRecording
                    } else {
                        Spacer(minLength: 0)
                    }
                    VoiceCaptureView(
                        onLevel: { model.updateLevel($0) },
                        onTranscript: model.updateTranscript,
                        onRecording: model.recognize
                    )
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 8)
            }
        }
        .presentationDetents([.large])
        .task(id: model.isDictating) {
            if model.isDictating { await model.previewProducts() }
        }
        .sheet(item: $selecting) { selection in
            MealProductPicker(api: api, initialQuery: selection.query, initialProducts: selection.candidates) { product in
                model.select(product, id: selection.id)
            }
        }
        .interactiveDismissDisabled(model.isDictating || model.saving || model.rows.contains { $0.saved })
    }

    private var liveRecording: some View {
        VStack(spacing: 10) {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(model.rows) { row in
                        liveProduct(row)
                            .transition(.opacity)
                            .task(id: row.query) {
                                await model.loadCandidates(id: row.id, query: row.query, debounce: VoicePolicy.liveSearchDebounce)
                            }
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: model.recognitionRevision)
                .padding(.vertical, 2)
            }
            .defaultScrollAnchor(.bottom)
            .scrollBounceBehavior(.basedOnSize)

            if !model.transcript.isEmpty {
                VoiceTranscriptText(
                    text: model.transcript,
                    committed: model.committedText,
                    isDictating: model.isDictating,
                    maxHeight: typeSize.isAccessibilitySize ? 184 : 104
                )
                .padding(.vertical, 12)
                .padding(.horizontal, 15)
                .glassEffect(.regular, in: .rect(cornerRadius: 20))
                .accessibilityLabel("Расшифровка")
                .accessibilityValue(model.transcript)
            } else if model.isDictating {
                Text("Слушаю…")
                    .expFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .glassEffect(.regular, in: .rect(cornerRadius: 20))
            }
        }
    }

    private func liveProduct(_ row: VoiceRow) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                liveProductTitle(row)
                Spacer(minLength: 4)
                liveProductAmount(row)
            }
            VStack(alignment: .leading, spacing: 5) {
                liveProductTitle(row)
                liveProductAmount(row)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .mealCard()
        .accessibilityElement(children: .combine)
    }

    private func liveProductTitle(_ row: VoiceRow) -> some View {
        Text(row.product?.name ?? row.name)
            .expFont(.subheadline, weight: .semibold)
            .lineLimit(2)
    }

    private func liveProductAmount(_ row: VoiceRow) -> some View {
        let spokenAmount = row.amount.flatMap { amount in
            row.spokenUnit.map { "\(VoiceRow.formatAmount(amount)) \($0.label)" }
        }
        return Text(spokenAmount ?? row.weight.map { "\(VoiceRow.formatAmount($0)) г" } ?? "Без веса")
            .expFont(.footnote, weight: .medium)
            .foregroundStyle(row.weight == nil ? Color.secondary : ExpCalcStyle.green)
            .monospacedDigit()
            .fixedSize()
    }

    private var input: some View {
        @Bindable var model = model
        return MealPopup(title: "Голос / Текст", subtitle: "Расскажи или напиши, что съел", close: close) {
            VStack(spacing: 14) {
                ExpPrimaryButton(title: "Записать голосом", icon: "mic.fill") {
                    model.transcript = ""
                    model.error = nil
                    model.usingVoice = true
                }
                TextField("Например, рис 150 г и два яйца", text: $model.typedText, axis: .vertical)
                    .lineLimit(3...7)
                    .expInputSurface()
                    .accessibilityLabel("Описание приёма пищи")
                if let error = model.error {
                    Text(error).expFont(.footnote).foregroundStyle(.red)
                }
                Button {
                    model.parsing = true
                } label: {
                    Text(model.parsing ? "Разбираю…" : "Разобрать текст")
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.glass)
                .tint(.primary)
                .disabled(model.typedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .disabled(model.parsing)
        }
        .task(id: model.parsing) {
            if model.parsing { await model.parseText() }
        }
    }

    private var review: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 14) {
            if onCollect == nil {
                MealPicker(selection: $model.chosenMeal, initial: initialMeal)
                    .disabled(model.saving || model.rows.contains(where: { $0.saved }))
            }
            ForEach($model.rows) { $row in
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        TextField("Название продукта", text: $row.name)
                            .accessibilityLabel("Название продукта")
                            .expInputSurface()
                            .onChange(of: row.name) {
                                row.clearMatch()
                            }
                        HStack(spacing: 4) {
                            TextField(row.servingWeight.map(VoiceRow.formatAmount) ?? "0", text: $row.grams)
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
                                model.rows.removeAll { $0.id == id }
                            }
                        }
                    }
                    if let unit = row.spokenUnit {
                        HStack(spacing: 8) {
                            TextField("0", text: $row.quantity)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel("Количество, \(unit.label)")
                                .frame(width: 48)
                            Text(unit.label)
                            Spacer(minLength: 4)
                            if row.weight == nil {
                                Text("Укажи вес в граммах")
                            } else if row.grams.isEmpty, let weight = row.servingWeight {
                                Text("= \(VoiceRow.formatAmount(weight)) г")
                            }
                        }
                        .expFont(.caption)
                        .foregroundStyle(.secondary)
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
                            ExpSymbol("chevron.down", size: 12)
                        }
                        .expFont(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    if row.product != nil && !row.saved && !ConnectionPresenter.shared.isOffline {
                        Button {
                            row.useEstimate = true
                            row.product = nil
                        } label: {
                            Label("Создать продукт с ИИ", fixedSymbol: "sparkles", size: 14)
                        }
                        .expFont(.caption)
                    }
                    if row.product == nil && !row.saved {
                        Text(ConnectionPresenter.shared.isOffline ? "Выберите сохранённый продукт." : "При сохранении ИИ оценит КБЖУ и создаст продукт.")
                            .expFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if row.saved {
                        Label("Сохранено", fixedSymbol: "checkmark.circle.fill").foregroundStyle(.green)
                    } else if let message = row.error {
                        Label(message, fixedSymbol: "exclamationmark.circle").foregroundStyle(.red)
                    }
                }
                .mealCard()
                .disabled(model.saving || row.saved)
                .task(id: row.query) {
                    await model.loadCandidates(id: row.id, query: row.query)
                }
                .task(id: row.product?.id) {
                    await model.loadServingDetails(id: row.id)
                }
            }
            if let error = model.error {
                Label(error, fixedSymbol: "exclamationmark.circle").foregroundStyle(.red)
            }
            if model.rows.isEmpty {
                Text("Все строки удалены.").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
            Button {
                model.rows.append(VoiceRow(name: "", grams: "", cookingMethod: nil))
            } label: {
                Label("Добавить продукт", fixedSymbol: "plus")
            }
            .buttonStyle(.glass)
            .tint(.primary)
            .disabled(model.saving)
            ViewThatFits(in: .horizontal) {
                HStack { reviewActions }
                VStack { reviewActions }
            }
        }
    }

    @ViewBuilder
    private var reviewActions: some View {
        Button {
            model.restart()
        } label: {
            Text(onCollect == nil ? "Записать ещё раз" : "Ввести заново").frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.glass)
        .tint(.primary)
        .disabled(model.saving || model.rows.contains { $0.saved })
        Button {
            Task { await save() }
        } label: {
            Text(model.saving ? "Сохраняю…" : (onCollect == nil ? "Сохранить" : "Добавить в список"))
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.glassProminent)
        .tint(.primary)
        .disabled(!model.canSave(offline: ConnectionPresenter.shared.isOffline))
    }

    private func save() async {
        switch await model.save(day: day, collecting: onCollect != nil, offline: ConnectionPresenter.shared.isOffline) {
        case .pending: break
        case .saved: close()
        case .collected(let items): onCollect?(items, model.sampleID)
        }
    }

    private func close() {
        if model.rows.contains(where: \.saved) { onSaved() }
        dismiss()
    }
}
