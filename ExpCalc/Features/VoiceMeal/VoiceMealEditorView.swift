import ExpotionDesign
import SwiftUI

struct VoiceMealEditorView: View {
    let api: APIClient
    let day: String
    let initialMeal: MealType?
    let onSaved: () -> Void
    let pendingItems: [MealBasket.Item]
    var recordImmediately = false
    var onCollect: (([(Product, Double)]) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model: VoiceMealEditorModel
    @State private var selecting: Selection?

    init(api: APIClient, day: String, initialMeal: MealType? = nil, onSaved: @escaping () -> Void,
         recordImmediately: Bool = false, pendingItems: [MealBasket.Item] = [], onCollect: (([(Product, Double)]) -> Void)? = nil) {
        self.pendingItems = pendingItems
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
        var editing: Product? = nil
        var grams: Double? = nil
        var adding = false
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
                    if model.hasPrevious && !model.isDictating && !model.extracting && !model.hasRecording {
                        Button("Вернуться к продуктам") { model.returnToReview() }
                    }
                    liveRecording
                    VoiceCaptureView(
                        onTranscript: model.updateTranscript,
                        onRecording: model.recognize
                    )
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 8)
            }
        }
        .presentationBackground(ExpCalcStyle.canvas)
        .presentationDetents([.large])
        .task(id: model.isDictating) {
            if model.isDictating { await model.previewProducts() }
        }
        .sheet(item: $selecting) { selection in
            let diary = PortionDiary(api: api, day: day, pending: pendingItems)
            if let product = selection.editing {
                FoodAmountForm(product: product, title: "Порция", buttonTitle: "Готово",
                               initialGrams: selection.grams, initialMeal: model.chosenMeal ?? initialMeal,
                               showsMealPicker: false, diary: diary, onClose: { selecting = nil }) { product, grams, meal in
                    model.setPortion(product, grams: grams, id: selection.id, meal: meal)
                    selecting = nil
                }
                .presentationBackground(ExpCalcStyle.canvas)
            } else {
                MealProductPicker(api: api, creation: diary, initialQuery: selection.query, initialProducts: selection.candidates) { product in
                    if selection.adding {
                        model.rows.append(VoiceRow(name: product.name, grams: "", product: product))
                    } else {
                        model.select(product, id: selection.id)
                    }
                    selecting = nil
                }
            }
        }
        .interactiveDismissDisabled(model.isDictating || model.saving || model.rows.contains { $0.saved })
    }

    private var liveRecording: some View {
        VStack(spacing: 10) {
            ScrollView {
                productList
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: model.recognitionRevision)
                .padding(.vertical, 2)
            }
            .defaultScrollAnchor(.top, for: .alignment)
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

    private var productList: some View {
        VStack(spacing: 14) {
            VoiceMealSummary(api: api, day: day, rows: model.rows, pendingItems: pendingItems)
            ForEach(model.rows) { row in
                VoiceProductCard(row: row, edit: {
                    selecting = Selection(id: row.id, query: row.query, candidates: row.candidates,
                                          editing: row.product, grams: row.weight)
                }, search: {
                    selecting = Selection(id: row.id, query: row.query, candidates: row.candidates)
                }, remove: { model.remove(row) })
                .disabled(model.saving)
                .task(id: row.query) {
                    await model.loadCandidates(id: row.id, query: row.query,
                        debounce: model.reviewing ? VoicePolicy.reviewSearchDebounce : VoicePolicy.liveSearchDebounce)
                }
                .task(id: row.product?.id) { await model.loadServingDetails(id: row.id) }
            }
            if model.showSkeleton {
                VoiceProductSkeleton()
            }
        }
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
                if model.hasPrevious {
                    Button("Вернуться к продуктам") { model.returnToReview() }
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
                    Label(model.parsing ? "Разбираю…" : "Разобрать текст", fixedSymbol: "text.magnifyingglass", size: 13)
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.glass)
                .tint(.primary)
                .disabled(model.typedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .disabled(model.parsing)
            if model.parsing { productList }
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
            productList
            if let error = model.error {
                Label(error, fixedSymbol: "exclamationmark.circle").foregroundStyle(.red)
            }
            if model.rows.isEmpty {
                Text("Все строки удалены.").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
            Button {
                selecting = Selection(id: UUID(), query: "", candidates: [], adding: true)
            } label: {
                Label("Добавить продукт", fixedSymbol: "plus", size: 13).fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 34)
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
            model.supplement()
        } label: {
            Label("Дополнить", fixedSymbol: "waveform", size: 13).frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.glass)
        .tint(.primary)
        .disabled(model.saving || model.rows.contains { $0.saved })
        Button {
            Task { await save() }
        } label: {
            Label(model.saving ? "Сохраняю…" : (onCollect == nil ? "Сохранить" : "В список"), fixedSymbol: "checkmark", size: 13)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.glassProminent)
        .tint(.primary)
        .disabled(!model.canSave)
    }

    private func save() async {
        switch await model.save(day: day, collecting: onCollect != nil) {
        case .pending: break
        case .saved: close()
        case .collected(let items): onCollect?(items)
        }
    }

    private func close() {
        if model.rows.contains(where: \.saved) { onSaved() }
        dismiss()
    }
}
