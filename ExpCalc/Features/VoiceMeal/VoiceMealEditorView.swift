import ExpotionDesign
import SwiftUI

struct VoiceMealEditorView: View {
    let api: APIClient
    let day: String
    let initialMeal: MealType?
    let onSaved: () -> Void
    let pendingItems: [MealBasket.Item]
    var onCollect: (([MealBasket.Item]) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model: VoiceMealEditorModel
    @Environment(AccountSettings.self) private var account
    @State private var permissionHeight: CGFloat = 440
    @State private var acceptsTraining = false
    @State private var checkedTraining = false
    @State private var checkingTraining = true

    private var canRecord: Bool {
        account.aiSharingAllowed && checkedTraining && account.trainingAllowed
    }
    @State private var meter = VoiceLightMeter()
    @State private var selecting: Selection?

    init(api: APIClient, day: String, initialMeal: MealType? = nil, onSaved: @escaping () -> Void,
         pendingItems: [MealBasket.Item] = [], onCollect: (([MealBasket.Item]) -> Void)? = nil) {
        self.pendingItems = pendingItems
        self.api = api
        self.day = day
        self.initialMeal = initialMeal
        self.onSaved = onSaved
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
        var editing: Product? = nil
        var grams: Double? = nil
        var adding = false
    }

    private var permission: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "sparkles")
                    .font(.largeTitle)
                    .foregroundStyle(ExpCalcStyle.green)
                    .accessibilityHidden(true)
                Text(L("Разрешить обработку с помощью ИИ?"))
                    .expFont(.title2, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
                Text(L("Для разбора еды Expotion передаёт описание в OpenRouter и провайдеру модели. Если расшифровка на устройстве недоступна, передаётся аудиозапись. Можно заполнить вручную."))
                    .expFont(.subheadline)
                    .foregroundStyle(.secondary)
                if !checkedTraining {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(L("Разрешаю сохранять данные для дообучения ИИ"), isOn: $acceptsTraining)
                            .expFont(.subheadline, weight: .semibold)
                            .tint(ExpCalcStyle.green)
                            .accessibilityIdentifier("ai.training")
                        Text(AccountSettings.trainingDisclosure)
                            .expFont(.footnote).foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                }
                if let error = account.trainingError {
                    Text(error).expFont(.footnote).foregroundStyle(.red)
                }
                VStack(spacing: 8) {
                    ExpPrimaryButton(title: L("Разрешить")) {
                        Task {
                            if !checkedTraining {
                                guard acceptsTraining, await account.setTraining(true) else { return }
                                model.trainingEpoch = account.training.consentEpoch
                                checkedTraining = true
                            }
                            account.setAISharing(true)
                        }
                    }
                    .disabled(!checkedTraining && !acceptsTraining)
                    .accessibilityIdentifier("ai.allow")
                    Button(role: .cancel, action: close) {
                        Text(L("Отменить"))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ai.decline")
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(20)
            .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { permissionHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color(uiColor: .systemBackground))
    }

    var body: some View {
        Group {
            if checkingTraining {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !canRecord {
                permission.disabled(account.trainingBusy)
            } else if model.reviewing {
                MealPopup(title: onCollect == nil ? L("Голосовая запись") : L("Голос / Текст"),
                          subtitle: onCollect == nil ? L("Проверь и сохрани") : L("Проверь продукты и порции"), close: {
                    if !model.saving { close() }
                }) {
                    review
                        .submitLabel(.return)
                        .onSubmit { Task { await save() } }
                }
            } else if !model.usingVoice {
                input
            } else {
                VStack(spacing: 10) {
                    HStack {
                        Text(L("Запись голосом"))
                            .expFont(.title2, weight: .semibold)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 8)
                        ExpIconButton(title: L("Ввести текст"), icon: "keyboard") {
                            if !model.transcript.isEmpty { model.typedText = model.transcript }
                            model.isDictating = false
                            model.usingVoice = false
                        }
                        .disabled(model.extracting)
                        ExpIconButton(title: L("Закрыть"), icon: "xmark", action: close)
                    }
                    if model.hasPrevious && !model.isDictating && !model.extracting && !model.hasRecording {
                        Button(L("Вернуться к продуктам")) { model.returnToReview() }
                    }
                    liveRecording
                        .environment(\.voiceLightMeter, meter)
                    VoiceCaptureView(
                        meter: meter, onTranscript: model.updateTranscript,
                        onRecording: model.recognize
                    )
                }
                .padding(.horizontal, recordingInset)
                .padding(.top, 14)
                .padding(.bottom, 8)
            }
        }
        .presentationBackground(ExpCalcStyle.canvas)
        .task {
            model.onTrainingExample = account.enqueueTraining
            checkedTraining = await account.checkTraining()
            model.trainingEpoch = account.training.consentEpoch
            checkingTraining = false
        }
        .onChange(of: account.trainingAllowed) { _, allowed in
            if !allowed { checkedTraining = false; acceptsTraining = false }
        }
        .interactiveDismissDisabled(account.trainingBusy)
        .presentationDetents(canRecord ? [.large] : [.height(permissionHeight)])
        .presentationDragIndicator(canRecord ? .hidden : .visible)
        .presentationCornerRadius(canRecord ? 28 : 34)
        .sheet(item: $selecting) { selection in
            let diary = PortionDiary(api: api, day: day, pending: pendingItems)
            if let product = selection.editing {
                FoodAmountForm(product: product, title: L("Порция"), buttonTitle: L("Готово"),
                               initialGrams: selection.grams, initialMeal: model.chosenMeal ?? initialMeal,
                               showsMealPicker: false, diary: diary, onClose: { selecting = nil }) { product, grams, meal in
                    model.setPortion(product, grams: grams, id: selection.id, meal: meal)
                    selecting = nil
                }
                .presentationBackground(ExpCalcStyle.canvas)
            } else {
                AddFoodView(api: api, day: day, productSearch: .voice, initialQuery: selection.query, onProductSelected: { product, portion in
                    if selection.adding {
                        var row = VoiceRow(name: product.name, grams: "", product: product)
                        if let portion { row.apply(portion) }
                        model.rows.append(row)
                    } else {
                        model.select(product, id: selection.id)
                        if let portion, let index = model.rows.firstIndex(where: { $0.id == selection.id }) {
                            model.rows[index].apply(portion)
                        }
                    }
                }, onSaved: {})
                .presentationBackground(ExpCalcStyle.canvas)
            }
        }
        .interactiveDismissDisabled(model.isDictating || model.saving || model.rows.contains { $0.saved })
    }

    private let recordingInset: CGFloat = 16

    private var liveRecording: some View {
        VStack(spacing: 10) {
            ScrollView {
                productList
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: model.recognitionRevision)
                    .padding(.horizontal, recordingInset)
                    .padding(.top, 2)
                    .padding(.bottom, recordingInset)
            }
            // Leave room inside the scroll viewport for the halo on either side.
            .padding(.horizontal, -recordingInset)
            .defaultScrollAnchor(.top, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)

            if model.isDictating || !model.transcript.isEmpty {
                Group {
                    if model.transcript.isEmpty {
                        Text(L("Слушаю…"))
                            .expFont(.body)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        VoiceTranscriptText(
                            text: model.transcript,
                            committed: model.committedText,
                            isDictating: model.isDictating,
                            maxHeight: typeSize.isAccessibilitySize ? 184 : 104
                        )
                        .accessibilityLabel(L("Расшифровка"))
                        .accessibilityValue(model.isDictating ? model.committedText : model.transcript)
                    }
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 15)
                .background {
                    if model.isDictating || model.extracting {
                        VoiceRecognitionGlow(radius: 20, processing: model.extracting)
                    }
                }
                .glassEffect(.regular, in: .rect(cornerRadius: 20))
            }
        }
    }

    private var productList: some View {
        VStack(spacing: 14) {
            VoiceMealSummary(api: api, day: day, rows: model.rows, pendingItems: pendingItems)
            ForEach(model.rows) { row in
                MealProductCard(product: row.product, grams: row.weight, fallbackName: row.name,
                                detail: row.cookingMethod, amount: row.amount, unit: row.spokenUnit?.label,
                                loading: row.product == nil && row.query.count >= VoiceProductMatcher.minimumQueryLength && row.searchedName != row.query,
                                saved: row.saved, error: row.error, edit: {
                    selecting = Selection(id: row.id, query: row.query,
                                          editing: row.product, grams: row.weight)
                }, search: {
                    selecting = Selection(id: row.id, query: row.query)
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
        return MealPopup(title: L("Голос / Текст"), subtitle: L("Расскажи или напиши, что съел"), close: close) {
            VStack(spacing: 14) {
                ExpPrimaryButton(title: L("Записать голосом"), icon: "mic.fill") {
                    model.transcript = ""
                    model.error = nil
                    model.usingVoice = true
                }
                TextField(L("Например, рис 150 г и два яйца"), text: $model.typedText, axis: .vertical)
                    .lineLimit(1...4)
                    .expInputSurface()
                    .voiceRecognitionGlow(active: model.parsing || !model.typedText.isEmpty,
                                          cornerRadius: ExpCalcStyle.smallCardRadius)
                    .accessibilityLabel(L("Описание приёма пищи"))
                if let error = model.error {
                    Text(error).expFont(.footnote).foregroundStyle(.red)
                }
                Button {
                    model.parsing = true
                } label: {
                    Label(model.parsing ? L("Разбираю…") : L("Разобрать текст"), fixedSymbol: "text.magnifyingglass", size: 13)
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
                Text(L("Все строки удалены.")).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
            secondaryAction(L("Добавить продукт"), symbol: "plus") {
                selecting = Selection(id: UUID(), query: "", adding: true)
            }
            .disabled(model.saving)
            ViewThatFits(in: .horizontal) {
                HStack { reviewActions }
                VStack { reviewActions }
            }
        }
    }

    @ViewBuilder
    private var reviewActions: some View {
        secondaryAction(L("Дополнить"), symbol: "waveform", action: model.supplement)
            .disabled(model.saving || model.rows.contains { $0.saved })
        ExpPrimaryButton(
            title: model.saving ? L("Сохраняю…") : L("Сохранить"),
            icon: "checkmark", diameter: ExpCalcStyle.minimumTapSize
        ) {
            Task { await save() }
        }
        .disabled(!model.canSave)
        .accessibilityIdentifier("voice.save")
    }

    private func secondaryAction(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, fixedSymbol: symbol, size: 13)
                .font(.body)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: ExpCalcStyle.minimumTapSize)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityLabel(title)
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
