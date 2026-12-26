import SwiftUI
import WebKit

struct StartupBannerModifier: ViewModifier {
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content.onChange(of: phase, initial: true) { _, phase in
            if phase == .active { StartupNotice.shared.activate() }
        }
    }
}

// One request per process, independent of login, onboarding and diary refreshes.
@MainActor
private final class StartupNotice {
    static let shared = StartupNotice()
    private var started = false
    private var pending: StartupBanner?
    private var window: UIWindow?
    private var expiry: Task<Void, Never>?

    func activate() {
        if let pending, pending.expiresAt <= Date() { close() }
        guard !started else { presentIfReady(); return }
        started = true
        Task {
            #if DEBUG
            let process = ProcessInfo.processInfo
            if process.arguments.contains("-expcalcSmokeTest") {
                guard process.arguments.contains("-startupNoticeFixture") else { return }
                pending = StartupBanner(id: "fixture", html: """
                    <h2>Проверка уведомления</h2><p>Дневник доступен.</p>
                    <script>document.body.innerHTML='Script ran'</script>
                    """, expiresAt: Date().addingTimeInterval(60))
            } else if process.arguments.contains("-guestLoginFixture") ||
                        process.environment["XCTestConfigurationFilePath"] != nil {
                return
            } else {
                pending = await StartupBanner.fetch()
            }
            #else
            pending = await StartupBanner.fetch()
            #endif
            presentIfReady()
        }
    }

    private func presentIfReady() {
        guard window == nil, let banner = pending, banner.expiresAt > Date(),
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) else { return }
        let overlay = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: NoticeCard(
            html: banner.html,
            enable: { [weak overlay] in overlay?.isUserInteractionEnabled = true },
            close: { [weak self] in self?.close() }
        ))
        host.view.backgroundColor = .clear
        host.view.accessibilityViewIsModal = true
        overlay.rootViewController = host
        overlay.isUserInteractionEnabled = false
        overlay.windowLevel = .normal + 2
        scene.keyWindow?.endEditing(true)
        window = overlay
        overlay.isHidden = false
        expiry = Task { [weak self] in
            while banner.expiresAt > Date() {
                do { try await Task.sleep(for: .seconds(min(3600, max(0, banner.expiresAt.timeIntervalSinceNow)))) }
                catch { return }
            }
            self?.close()
        }
    }

    private func close() {
        expiry?.cancel()
        expiry = nil
        window?.isHidden = true
        window = nil
        pending = nil
    }
}

private struct NoticeCard: View {
    let html: String
    let enable: () -> Void
    let close: () -> Void
    @State private var ready = false
    @State private var contentHeight: CGFloat = 110

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black.opacity(0.32).ignoresSafeArea().onTapGesture(perform: close)
                    .accessibilityHidden(true)
                VStack(spacing: 0) {
                    HStack {
                        Text("Expotion").font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button(action: close) {
                            Image(systemName: "xmark").font(.system(size: 18, weight: .semibold))
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.glass)
                        .accessibilityLabel(L("Закрыть"))
                        .accessibilityIdentifier("startup.close")
                        .accessibilityShowsLargeContentViewer { Label(L("Закрыть"), systemImage: "xmark") }
                    }
                    .padding(.leading, 22).padding(.trailing, 12).padding(.vertical, 10)
                    NoticeHTML(html: html, height: $contentHeight, ready: {
                        ready = true
                        enable()
                    }, failed: close)
                    .frame(height: min(contentHeight, proxy.size.height * 0.6))
                }
                .frame(maxWidth: 430)
                .background(.background, in: RoundedRectangle(cornerRadius: 28))
                .clipShape(RoundedRectangle(cornerRadius: 28))
                .accessibilityElement(children: .contain)
                .accessibilityAction(.escape, close)
                .padding(20)
            }
            .opacity(ready ? 1 : 0)
            .accessibilityHidden(!ready)
            .task {
                try? await Task.sleep(for: .seconds(4))
                if !ready && !Task.isCancelled { close() }
            }
        }
    }
}

private struct NoticeHTML: UIViewRepresentable {
    let html: String
    @Binding var height: CGFloat
    let ready: () -> Void
    let failed: () -> Void

    func makeCoordinator() -> Delegate { Delegate(parent: self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 340, height: 110), configuration: config)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.allowsLinkPreview = false
        view.loadHTMLString("""
        <!doctype html><html lang="ru"><head>
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; base-uri 'none'; form-action 'none'; style-src 'unsafe-inline'; img-src data:">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="color-scheme" content="light dark">
        <style>body{margin:0;padding:0 22px 22px;font:-apple-system-body;overflow-wrap:anywhere}
        img{max-width:100%;height:auto}body>:first-child{margin-top:0}</style></head>
        <body>\(html)</body></html>
        """, baseURL: nil)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Delegate: NSObject, WKNavigationDelegate {
        let parent: NoticeHTML
        private var initial = true
        init(parent: NoticeHTML) { self.parent = parent }

        func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            guard initial, action.targetFrame?.isMainFrame == true,
                  action.request.url?.absoluteString == "about:blank" else {
                decisionHandler(.cancel)
                return
            }
            initial = false
            decisionHandler(.allow)
        }
        func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
            // Measure the document, not the scroll view's initial viewport.
            // Fixed local expression in an isolated world. Page scripts stay disabled.
            view.evaluateJavaScript("document.body.getBoundingClientRect().height",
                                    in: nil, in: .defaultClient) { [weak self] result in
                guard let self else { return }
                if case let .success(value) = result, let points = value as? Double, points.isFinite {
                    self.parent.height = max(110, ceil(points))
                } else {
                    self.parent.height = 250
                }
                self.parent.ready()
            }
        }
        func webView(_ view: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { parent.failed() }
        func webView(_ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { parent.failed() }
        func webViewWebContentProcessDidTerminate(_ view: WKWebView) { parent.failed() }
    }
}
