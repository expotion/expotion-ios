import SwiftUI

struct EmailLoginSheet: View {
    let request: @MainActor (String) async throws -> Int
    let verify: @MainActor (String, String) async throws -> Void

    let initialEmail: String

    private enum Field { case email, code }

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var address = ""
    @State private var code = ""
    @State private var expiresAt: Date?
    @State private var resendAt = Date.distantPast
    @State private var retryAt = Date.distantPast
    @State private var failure: String?
    @State private var operation: Task<Void, Never>?

    @State private var verifying = false
    private var email: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var validEmail: Bool {
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && parts.allSatisfy { !$0.isEmpty } && !email.contains(where: \.isWhitespace)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(expiresAt == nil ? "Вход по почте" : "Введите код")
                    .expFont(.title2, weight: .bold)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                ExpIconButton(title: "Отмена", icon: "xmark") {
                    operation?.cancel()
                    dismiss()
                }
                .disabled(verifying)
                .accessibilityIdentifier("login.cancel")
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(expiresAt == nil
                         ? "Пришлём на электронную почту шестизначный код для входа."
                         : "Код отправлен на \(email). Он действует 10 минут.")
                        .foregroundStyle(.secondary)
                    input
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
                        .disabled(operation != nil)
                    if let failure {
                        Text(failure).expFont(.footnote).foregroundStyle(.red)
                    }
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        controls(now: context.date)
                    }
                }
                .padding(20)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(ExpCalcStyle.canvas)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(verifying)
        .presentationCornerRadius(28)
        .onAppear { address = initialEmail; focus = .email }
        .onDisappear { operation?.cancel() }
    }

    @ViewBuilder private var input: some View {
        if expiresAt == nil {
            TextField("you@example.com", text: $address)
                .keyboardType(.emailAddress)
                .textContentType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.send)
                .focused($focus, equals: .email)
                .onSubmit { submit(.email) }
                .accessibilityLabel("Электронная почта")
                .accessibilityIdentifier("login.email")
        } else {
            TextField("000000", text: Binding(
                get: { code },
                set: { value in
                    code = String(value.filter { $0.isASCII && $0.isNumber }.prefix(6))
                    failure = nil
                }
            ))
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
            .expFont(.title2, weight: .semibold, design: .monospaced)
            .focused($focus, equals: .code)
            .onSubmit { submit(.code) }
            .accessibilityLabel("Код из письма")
            .accessibilityIdentifier("login.code")
        }
    }

    @ViewBuilder private func controls(now: Date) -> some View {
        let wait = max(0, Int(ceil(max(resendAt, retryAt).timeIntervalSince(now))))
        let blocked = operation != nil || now < retryAt
        VStack(spacing: 14) {
            if operation != nil {
                ProgressView().accessibilityLabel("Подождите")
            }
            if let expiresAt {
                if expiresAt <= now {
                    Text("Срок действия кода истёк. Запросите новый код.")
                        .expFont(.footnote).foregroundStyle(.red)
                } else {
                    ExpPrimaryButton(title: "Войти") { submit(.code) }
                        .disabled(blocked || code.count != 6)
                        .accessibilityIdentifier("login.verify")
                }
                Button(wait > 0 ? "Повторная отправка через \(wait) с" : "Отправить код ещё раз") {
                    submit(.email)
                }
                .disabled(blocked || wait > 0)
                .accessibilityIdentifier("login.resend")
                Button("Изменить почту") {
                    code = ""
                    failure = nil
                    self.expiresAt = nil
                    focus = .email
                }
                .disabled(operation != nil)
            } else {
                ExpPrimaryButton(title: wait > 0 ? "Отправить через \(wait) с" : "Получить код") {
                    submit(.email)
                }
                .disabled(blocked || !validEmail || wait > 0)
                .accessibilityIdentifier("login.submit")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func submit(_ field: Field) {
        guard operation == nil, Date.now >= retryAt, validEmail else { return }
        switch field {
        case .email:
            guard Date.now >= resendAt else { return }
        case .code:
            guard let expiresAt, expiresAt > .now, code.count == 6 else { return }
        }
        failure = nil
        let destination = email
        let digits = code
        operation = Task { @MainActor in
            defer { operation = nil }
            do {
                try Task.checkCancellation()
                switch field {
                case .email:
                    let retry = try await request(destination)
                    try Task.checkCancellation()
                    code = ""
                    resendAt = Date.now.addingTimeInterval(TimeInterval(retry))
                    expiresAt = Date.now.addingTimeInterval(600)
                    focus = .code
                case .code:
                    verifying = true
                    defer { verifying = false }
                    try await verify(destination, digits)
                    try Task.checkCancellation()
                    dismiss()
                }
            } catch {
                guard !Task.isCancelled else { return }
                if let limit = error as? EmailRateLimit {
                    retryAt = Date.now.addingTimeInterval(TimeInterval(limit.seconds))
                    failure = "Слишком много попыток. Попробуйте позже."
                } else {
                    failure = ConnectionRegion.inlineMessage(for: error)
                }
            }
        }
    }
}
