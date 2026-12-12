import SwiftUI

struct EmailLoginSheet: View {
    let request: @MainActor (String) async throws -> Int
    let verify: @MainActor (String, String) async throws -> Void

    let initialEmail: String
    let pending: DiarySession.PendingLogin?
    let cancelPending: @MainActor () -> Void
    @State private var initialized = false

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

    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var delivery = 0
    @State private var agreed = false
    @State private var pasteUnavailable = false
    @State private var pasteboardVersion: Int?
    @State private var lastDestination: String?
    @State private var showGmailError = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                LoginEnvelope(delivery: delivery)
                    .id(delivery)
                    .frame(width: 130, height: 98)
                    .rotationEffect(.degrees(-7))
                    .overlay(alignment: .bottomTrailing) {
                        if expiresAt != nil {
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
                Text(expiresAt == nil ? "Вход по почте" : "Введите код")
                    .font(.system(.title, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 12)
                if expiresAt == nil {
                    Text("Пришлём код для входа в Expotion")
                        .foregroundStyle(.secondary).padding(.top, 6)
                    emailInput.padding(.top, 18)
                } else {
                    Text("Отправили 6 цифр на").foregroundStyle(.secondary).padding(.top, 6)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { destinationLabel }.fixedSize()
                        VStack(spacing: 4) { destinationLabel }
                    }
                    codeInput.padding(.top, 18)
                    if pasteUnavailable && code.isEmpty {
                        Text("Вставка недоступна. Введите код вручную.")
                            .font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("login.pasteUnavailable")
                            .padding(.top, 6)
                    }
                    if email.lowercased().hasSuffix("@gmail.com") {
                        gmailButton
                    }
                }
                if let failure {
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
            .overlay(alignment: .topTrailing) {
                ExpIconButton(title: "Отмена", icon: "xmark", size: 36) {
                    operation?.cancel()
                    dismiss()
                }
                .disabled(verifying)
                .accessibilityIdentifier("login.cancel")
                .padding(18)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color(uiColor: .systemBackground))
        .presentationDetents([.height(398)])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(verifying)
        .presentationCornerRadius(34)
        .onAppear {
            guard !initialized else { return }
            initialized = true
            if let pending {
                address = pending.email
                agreed = true
                lastDestination = pending.email
                resendAt = pending.resendAt
                expiresAt = pending.expiresAt
                pasteboardVersion = UIPasteboard.general.changeCount
                focus = .code
            } else {
                address = initialEmail
                focus = .email
            }
        }
        .onDisappear { operation?.cancel(); pasteboardVersion = nil }
        .onChange(of: phase) { _, value in
            if value == .active { checkCopiedCode() }
        }
    }

    private var emailInput: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "envelope").foregroundStyle(.secondary)
                TextField("Электронная почта", text: $address)
                    .font(.body)
                    .multilineTextAlignment(.leading)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .focused($focus, equals: .email)
                    .onSubmit { submit(.email) }
                    .onChange(of: address) { failure = nil }
                    .accessibilityIdentifier("login.email")
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 53)
            .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 16))

            HStack(spacing: 12) {
                Toggle("Согласие с условиями", isOn: $agreed)
                    .labelsHidden()
                    .fixedSize()
                    .accessibilityIdentifier("login.agree")
                VStack(alignment: .leading, spacing: 1) {
                    Text("Я согласен с условиями")
                    Link(destination: URL(string: "https://expotion.tech/terms")!) {
                        Text("пользовательского соглашения \(Image(systemName: "arrow.up.right"))")
                            .fontWeight(.semibold)
                    }
                    .foregroundStyle(ExpCalcStyle.green)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
        .disabled(operation != nil)
    }

    @ViewBuilder private var destinationLabel: some View {
        Text(verbatim: email).fontWeight(.medium)
        Button("Изменить") {
            code = ""
            failure = nil
            showGmailError = false
            cancelPending()
            expiresAt = nil
            pasteboardVersion = nil
            focus = .email
        }
        .fontWeight(.semibold)
        .foregroundStyle(ExpCalcStyle.green)
        .disabled(operation != nil)
        .accessibilityIdentifier("login.change")
    }

    private var codeInput: some View {
        TextField("", text: Binding(get: { code }, set: { value in
            pasteUnavailable = false
            code = String(value.filter { $0.isASCII && $0.isNumber }.prefix(6))
            failure = nil
        }))
        .keyboardType(.numberPad)
        .textContentType(.oneTimeCode)
        .focused($focus, equals: .code)
        .accessibilityLabel("Код из письма")
        .accessibilityIdentifier("login.code")
        .foregroundStyle(.clear).tint(.clear)
        .frame(height: 56)
        .overlay {
            HStack(spacing: 6) {
                ForEach(0..<6, id: \.self) { index in
                    Text(index < code.count ? String(Array(code)[index]) : "")
                        .font(.system(size: 26, weight: .semibold).monospacedDigit())
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 13))
                        .overlay {
                            if index == code.count && focus == .code {
                                RoundedRectangle(cornerRadius: 13).stroke(ExpCalcStyle.green, lineWidth: 2)
                            }
                        }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .disabled(operation != nil)
        .onChange(of: code) {
            if code.count == 6 { submit(.code) }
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
                    Text("Открыть Gmail").fontWeight(.semibold)
                }.frame(minHeight: 44)
            }
            .accessibilityIdentifier("login.gmail")
            .foregroundStyle(ExpCalcStyle.green)
            if showGmailError {
                Link("Открыть Gmail в браузере", destination: URL(string: "https://mail.google.com/")!)
            }
        }.padding(.top, 6)
    }

    // Only inspect a new numeric clipboard item while waiting for this challenge.
    private func checkCopiedCode() {
        guard let previous = pasteboardVersion, let expiry = expiresAt, expiry > .now,
              operation == nil, code.isEmpty else { return }
        Task { @MainActor in
            // UIKit refreshes changeCount during foreground activation. Let it
            // settle before selecting the item to detect and requesting access.
            try? await Task.sleep(for: .milliseconds(350))
            guard UIApplication.shared.applicationState == .active, expiresAt == expiry,
                  pasteboardVersion == previous, code.isEmpty, operation == nil else { return }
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
                  UIApplication.shared.applicationState == .active, expiresAt == expiry,
                  expiry > .now, code.isEmpty, operation == nil else { return }
            guard let text = board.string else {
                pasteUnavailable = true
                return
            }
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard value.count == 6, value.allSatisfy({ $0.isASCII && $0.isNumber }) else { return }
            code = value
        }
    }

    @ViewBuilder private func controls(now: Date) -> some View {
        let limit = lastDestination == email ? max(resendAt, retryAt) : retryAt
        let wait = max(0, Int(ceil(limit.timeIntervalSince(now))))
        let blocked = operation != nil || now < retryAt
        VStack(spacing: 10) {
            if operation != nil {
                ProgressView().accessibilityLabel("Подождите")
            }
            if let expiresAt {
                if expiresAt <= now {
                    Text("Срок действия кода истёк. Запросите новый код.")
                        .font(.footnote).foregroundStyle(.red)
                } else if code.count == 6 && operation == nil {
                    Button("Войти") { submit(.code) }.disabled(blocked)
                }
                Button(wait > 0 ? "Отправить ещё раз через \(wait) с" : "Отправить код ещё раз") {
                    submit(.email)
                }
                .disabled(blocked || wait > 0)
                .accessibilityIdentifier("login.resend")
            } else {
                ExpPrimaryButton(title: wait > 0 ? "Отправить через \(wait) с" : "Получить код", diameter: 50) {
                    submit(.email)
                }
                .disabled(blocked || !validEmail || !agreed || wait > 0)
                .accessibilityIdentifier("login.submit")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, expiresAt == nil ? 16 : 8)
    }

    private func submit(_ field: Field) {
        guard operation == nil, Date.now >= retryAt, validEmail else { return }
        switch field {
        case .email:
            guard agreed, lastDestination != email || Date.now >= resendAt else { return }
            pasteUnavailable = false
            delivery += 1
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
                    lastDestination = destination
                    pasteboardVersion = UIPasteboard.general.changeCount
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

// Timings and layer coordinates match Marketing’s mail-bounce-v1 (720 × 600).
// The first run starts closed. Sending runs the closing segment, then opens again.
private struct LoginEnvelope: View {
    let delivery: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now
    @State private var finished = false

    private var duration: Double { delivery == 0 ? 1.6 : 2.5 }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: finished || reduceMotion)) { tick in
            let elapsed = max(0, tick.date.timeIntervalSince(start))
            let time = finished || reduceMotion ? 1.6 : Self.phase(elapsed, sending: delivery > 0)
            Canvas { context, size in
                Self.draw(time, in: &context, size: size)
            }
        }
        .task {
            guard !reduceMotion else { finished = true; return }
            do {
                try await Task.sleep(for: .seconds(duration))
                finished = true
            } catch { return }
        }
    }

    private static func phase(_ elapsed: Double, sending: Bool) -> Double {
        guard sending else { return min(elapsed, 1.6) }
        // Skip the idle holds at both ends of the original loop.
        return elapsed < 1.2 ? 2.79 + elapsed : min(1.6, elapsed - 1.2 + 0.30)
    }

    private static func curve(_ time: Double, _ points: [(Double, Double)]) -> Double {
        for (a, b) in zip(points, points.dropFirst()) where time <= b.0 {
            let progress = max(0, (time - a.0) / (b.0 - a.0))
            return a.1 + (b.1 - a.1) * (1 - cos(.pi * progress)) / 2
        }
        return points.last?.1 ?? 0
    }

    private static func draw(_ t: Double, in context: inout GraphicsContext, size: CGSize) {
        let scale = min(size.width / 720, size.height / 600)
        let bounds = CGRect(x: 0, y: 0, width: 720, height: 600)
        let jump = curve(t, [(0.46,0), (0.67,-32), (0.884,0), (1,-5), (1.13,0)])
        let stretch = curve(t, [(0.27,1), (0.45,0.924), (0.585,1.044), (0.72,1),
                                (0.884,0.951), (1.018,1.015), (1.16,1), (3.23,1),
                                (3.38,0.966), (3.49,1.017), (3.59,1), (3.708,0.96),
                                (3.82,1.011), (3.96,1)])
        context.translateBy(x: size.width / 2, y: size.height / 2 + scale * (230 + jump))
        context.scaleBy(x: scale / sqrt(stretch), y: scale * stretch)
        context.translateBy(x: -360, y: -530)

        let flap = curve(t, [(0.5,-1), (0.93,1), (1.04,0.957), (1.17,1),
                             (3.32,1), (3.7,-1), (3.78,-0.963), (3.88,-1)])
        var hinge = context
        hinge.translateBy(x: 0, y: 266)
        hinge.scaleBy(x: 1, y: flap)
        hinge.translateBy(x: 0, y: -266)
        if flap > 0 { hinge.draw(Image("MailInside"), in: bounds) }
        context.draw(Image("MailBack"), in: bounds)
        let lift = curve(t, [(0.72,442), (1.13,94), (1.305,126), (1.45,117),
                             (1.6,120), (2.82,120), (2.98,110), (3.38,442)])
        var letter = context
        letter.clip(to: Path(CGRect(x: 130, y: 0, width: 460, height: 490)))
        letter.draw(Image("MailPaper"), in: bounds.offsetBy(dx: 0, dy: lift - 120))
        context.draw(Image("MailFront"), in: bounds)
        if flap < 0 { hinge.draw(Image("MailLid"), in: bounds) }

        let rays: [(Double, Double, Double, Double)] = [(98,272,-32,-14), (557,121,32,-45), (588,169,53,-21)]
        for (index, ray) in rays.enumerated() {
            let k = curve(t - Double(index) * 0.055, [(1,0), (1.17,1.19), (1.28,0.93),
                                                       (1.4,1), (2.79,1), (2.985,0)])
            guard k > 0 else { continue }
            var line = Path()
            line.move(to: CGPoint(x: ray.0, y: ray.1))
            line.addLine(to: CGPoint(x: ray.0 + k * ray.2, y: ray.1 + k * ray.3))
            context.stroke(line, with: .color(Color(red: 0, green: 0.718, blue: 0.278)),
                           style: StrokeStyle(lineWidth: 20 * k, lineCap: .round))
        }
    }
}
