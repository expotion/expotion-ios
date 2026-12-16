import ExpotionDesign
import SwiftUI

struct EmailLoginSheet: View {
    let lookup: @MainActor (String) async throws -> EmailConsents
    let request: @MainActor (String, EmailConsents) async throws -> Int
    let verify: @MainActor (String, String) async throws -> Void

    let initialEmail: String
    let pending: DiarySession.PendingLogin?
    let cancelPending: @MainActor () -> Void
    @State private var initialized = false
    @State private var sheetHeight: CGFloat = 375

    private typealias Field = EmailLoginModel.Field
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var form = EmailLoginModel()

    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var pasteUnavailable = false
    @State private var pasteboardVersion: Int?
    @State private var showGmailError = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                LoginEnvelope(delivery: form.delivery)
                    .id(form.delivery)
                    .frame(width: 130, height: 98)
                    .rotationEffect(.degrees(-7))
                    .overlay(alignment: .bottomTrailing) {
                        if form.expiresAt != nil {
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(.black, in: Circle())
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                                .padding(.trailing, 20).padding(.bottom, 12)
                        }
                    }
                    .offset(y: 4)
                    .accessibilityHidden(true)
                Text(form.expiresAt == nil ? L("Вход по почте") : L("Введите код"))
                    .font(.system(.title, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 12)
                if form.expiresAt == nil {
                    Text(L("Пришлём код для входа в Expotion"))
                        .foregroundStyle(.secondary).padding(.top, 6)
                    emailInput.padding(.top, 18)
                    if let required = form.requiredConsents, required != EmailConsents() {
                        VStack(spacing: 16) {
                            if required.terms != nil {
                                consent($form.termsAccepted, id: "login.terms", prefix: L("Я согласен с условиями"),
                                        document: L("пользовательского соглашения"), page: .terms)
                            }
                            if required.personalData != nil {
                                consent($form.personalDataAccepted, id: "login.personalData", prefix: L("Я согласен на"),
                                        document: L("обработку персональных данных"), page: .consent)
                            }
                        }
                        .disabled(form.operation != nil)
                        .padding(.top, 16)
                    }
                } else {
                    Text(L("Отправили 6 цифр на")).foregroundStyle(.secondary).padding(.top, 6)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { destinationLabel }.fixedSize()
                        VStack(spacing: 4) { destinationLabel }
                    }
                    codeInput.padding(.top, 18)
                    if pasteUnavailable && form.code.isEmpty {
                        Text(L("Вставка недоступна. Введите код вручную."))
                            .font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("login.pasteUnavailable")
                            .padding(.top, 6)
                    }
                    if form.isGmail {
                        gmailButton
                    }
                }
                if let failure = form.failure {
                    Text(failure).font(.footnote).foregroundStyle(.red).padding(.top, 10)
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    controls(now: context.date)
                }
            }
            .font(.subheadline)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(20)
            .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { sheetHeight = $0 }
            .overlay(alignment: .topTrailing) {
                ExpIconButton(title: L("Отмена"), icon: "xmark", size: 36) {
                    form.operation?.cancel()
                    dismiss()
                }
                .disabled(form.verifying)
                .accessibilityIdentifier("login.cancel")
                .padding(18)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color(uiColor: .systemBackground))
        .presentationDetents([.height(sheetHeight)])
        .task(id: LookupKey(address: form.address, expiry: form.expiresAt, revision: form.revision)) {
            guard form.expiresAt == nil, form.validEmail else { return }
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            await form.checkConsents(using: lookup)
        }
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(form.verifying)
        .presentationCornerRadius(34)
        .onAppear {
            guard !initialized else { return }
            initialized = true
            form.restore(initialEmail: initialEmail, pending: pending)
            if pending != nil {
                pasteboardVersion = UIPasteboard.general.changeCount
                focus = .code
            } else {
                focus = .email
            }
        }
        .onDisappear { form.operation?.cancel(); pasteboardVersion = nil }
        .onChange(of: phase) { _, value in
            if value == .active { checkCopiedCode() }
        }
    }

    private struct LookupKey: Equatable {
        let address: String
        let expiry: Date?
        let revision: Int
    }

    private var emailInput: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "envelope").foregroundStyle(.secondary)
                TextField(L("Электронная почта"), text: $form.address)
                    .font(.body)
                    .multilineTextAlignment(.leading)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .focused($focus, equals: .email)
                    .onSubmit { submit(.email) }
                    .accessibilityIdentifier("login.email")
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 53)
            .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 16))
        }
        .disabled(form.operation != nil)
    }

    private func consent(_ accepted: Binding<Bool>, id: String, prefix: String, document: String, page: LegalDocument) -> some View {
        HStack(spacing: 12) {
            Toggle("\(prefix) \(document)", isOn: accepted)
                .labelsHidden()
                .accessibilityLabel("\(prefix) \(document)")
                .accessibilityIdentifier(id)
                .tint(ExpCalcStyle.green)
                .fixedSize()
            VStack(alignment: .leading, spacing: 2) {
                Text(prefix)
                Link(destination: page.url) {
                    HStack(spacing: 4) {
                        Text(document).fontWeight(.medium)
                        Image(systemName: "arrow.up.right").accessibilityHidden(true)
                    }
                    .foregroundStyle(ExpCalcStyle.green)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var destinationLabel: some View {
        Text(verbatim: form.email).fontWeight(.medium)
        Button(L("Изменить")) {
            form.changeAddress()
            showGmailError = false
            cancelPending()
            pasteboardVersion = nil
            focus = .email
        }
        .fontWeight(.semibold)
        .foregroundStyle(ExpCalcStyle.green)
        .disabled(form.operation != nil)
        .accessibilityIdentifier("login.change")
    }

    private var codeInput: some View {
        TextField("", text: Binding(get: { form.code }, set: { value in
            pasteUnavailable = false
            form.enterCode(value)
        }))
        .keyboardType(.numberPad)
        .textContentType(.oneTimeCode)
        .focused($focus, equals: .code)
        .accessibilityLabel(L("Код из письма"))
        .accessibilityIdentifier("login.code")
        .foregroundStyle(.clear).tint(.clear)
        .frame(height: 56)
        .overlay {
            HStack(spacing: 6) {
                ForEach(0..<EmailChallenge.codeLength, id: \.self) { index in
                    Text(index < form.code.count ? String(Array(form.code)[index]) : "")
                        .font(.system(size: 26, weight: .semibold).monospacedDigit())
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 13))
                        .overlay {
                            if index == form.code.count && focus == .code {
                                RoundedRectangle(cornerRadius: 13).stroke(ExpCalcStyle.green, lineWidth: 2)
                            }
                        }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .disabled(form.operation != nil)
        .onChange(of: form.code) {
            if form.completeCode { submit(.code) }
        }
    }

    private var gmailButton: some View {
        VStack {
            Button {
                openURL(URL(string: "googlegmail://")!) { opened in
                    showGmailError = !opened
                }
            } label: {
                HStack(spacing: 6) {
                    Image("GmailMark").resizable().scaledToFit().frame(width: 17, height: 14)
                    Text(L("Открыть Gmail")).fontWeight(.semibold)
                }.frame(minHeight: 44)
            }
            .accessibilityIdentifier("login.gmail")
            .foregroundStyle(ExpCalcStyle.green)
            if showGmailError {
                Link(L("Открыть Gmail в браузере"), destination: URL(string: "https://mail.google.com/")!)
            }
        }.padding(.top, 6)
    }

    // Only inspect a new numeric clipboard item while waiting for this challenge.
    private func checkCopiedCode() {
        guard let previous = pasteboardVersion, let expiry = form.expiresAt, expiry > .now,
              form.operation == nil, form.code.isEmpty else { return }
        Task { @MainActor in
            // UIKit refreshes changeCount during foreground activation. Let it
            // settle before selecting the item to detect and requesting access.
            try? await Task.sleep(for: .milliseconds(350))
            guard UIApplication.shared.applicationState == .active, form.expiresAt == expiry,
                  pasteboardVersion == previous, form.code.isEmpty, form.operation == nil else { return }
            let board = UIPasteboard.general
            let version = board.changeCount
            guard version != previous else { return }
            pasteboardVersion = version
            // UIKit calls back on its own pasteboard queue. Only a Bool crosses
            // that boundary. Read the clipboard and update the form on MainActor.
            let numeric: Bool = await withCheckedContinuation { continuation in
                board.detectPatterns(for: [\.number]) { @Sendable result in
                    continuation.resume(returning: (try? result.get().isEmpty) == false)
                }
            }
            guard numeric, board.changeCount == version, pasteboardVersion == version,
                  UIApplication.shared.applicationState == .active, form.expiresAt == expiry,
                  expiry > .now, form.code.isEmpty, form.operation == nil else { return }
            guard let text = board.string else {
                pasteUnavailable = true
                return
            }
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard EmailChallenge.isCode(value) else { return }
            form.enterCode(value)
        }
    }

    @ViewBuilder private func controls(now: Date) -> some View {
        let wait = form.waitSeconds(at: now)
        VStack(spacing: 10) {
            if form.operation != nil {
                ProgressView().accessibilityLabel(L("Подождите"))
            }
            if let expiresAt = form.expiresAt {
                if expiresAt <= now {
                    Text(L("Срок действия кода истёк. Запросите новый код."))
                        .font(.footnote).foregroundStyle(.red)
                } else if form.completeCode && form.operation == nil {
                    ExpPrimaryButton(title: L("Войти"), diameter: 50) {
                        submit(.code)
                    }
                    .disabled(!form.canSubmit(.code, at: now))
                    .accessibilityIdentifier("login.verify")
                }
                Button(wait > 0 ? L("Отправить ещё раз через %lld с", wait) : L("Отправить код ещё раз")) {
                    submit(.email)
                }
                .disabled(!form.canSubmit(.email, at: now))
                .accessibilityIdentifier("login.resend")
            } else if form.lookupFailed {
                ExpPrimaryButton(title: wait > 0 ? L("Повторить через %lld с", wait) : L("Повторить проверку"), diameter: 50) {
                    form.retryLookup()
                }.disabled(wait > 0)
            } else {
                ExpPrimaryButton(title: wait > 0 ? L("Отправить через %lld с", wait) : L("Получить код"), diameter: 50) {
                    submit(.email)
                }
                .disabled(!form.canSubmit(.email, at: now))
                .accessibilityIdentifier("login.submit")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, form.expiresAt == nil ? 16 : 8)
    }

    private func submit(_ field: Field) {
        guard form.canSubmit(field, at: .now) else { return }
        if field == .email { pasteUnavailable = false }
        form.submit(field, request: request, verify: verify) { result in
            switch result {
            case .sent:
                pasteboardVersion = UIPasteboard.general.changeCount
                focus = .code
            case .signedIn:
                dismiss()
            }
        }
    }
}
