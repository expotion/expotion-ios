import ExpotionDesign
import SwiftUI
import WebKit

struct SupportChatView: View {
    let accountID: String
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false
    @State private var loading = true

    var body: some View {
        NavigationStack {
            Group {
                if failed {
                    ContentUnavailableView {
                        Label(L("Не удалось открыть чат"), systemImage: "bubble.left.and.exclamationmark.bubble.right")
                    } description: {
                        Text(L("Проверьте подключение или напишите на support@expotion.tech."))
                    } actions: {
                        Button(L("Повторить")) {
                            loading = true
                            failed = false
                        }
                    }
                } else {
                    SupportPage(accountID: accountID, loading: $loading, failed: $failed)
                        .id(accountID)
                        .overlay { if loading { ProgressView(L("Открываем чат…")) } }
                }
            }
            .navigationTitle(L("Техподдержка"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Закрыть"), systemImage: "xmark") { dismiss() }
                        .tint(.primary)
                        .accessibilityIdentifier("support.close")
                }
            }
        }
        .tint(ExpCalcStyle.green)
    }

    // LibreDesk stores the visitor's chat history in web storage. Never share
    // a web session with another guest, account, or API environment.
    private static func key(_ accountID: String) -> String { "expotion.support.store.\(accountID)" }

    fileprivate static func store(accountID: String) -> WKWebsiteDataStore {
        guard !accountID.isEmpty else { return .nonPersistent() }
        let key = key(accountID)
        let id = UserDefaults.standard.string(forKey: key).flatMap(UUID.init(uuidString:)) ?? UUID()
        UserDefaults.standard.set(id.uuidString, forKey: key)
        return WKWebsiteDataStore(forIdentifier: id)
    }

    static func removeData(accountID: String) async {
        let key = key(accountID)
        guard let id = UserDefaults.standard.string(forKey: key).flatMap(UUID.init(uuidString:)) else { return }
        UserDefaults.standard.removeObject(forKey: key)
        do {
            try await WKWebsiteDataStore.remove(forIdentifier: id)
        } catch {
            // A recently dismissed WKWebView can still hold the data store.
            let store = WKWebsiteDataStore(forIdentifier: id)
            await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        }
    }
}

private struct SupportPage: UIViewRepresentable {
    let accountID: String
    @Binding var loading: Bool
    @Binding var failed: Bool

    func makeCoordinator() -> Coordinator { Coordinator(page: self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = SupportChatView.store(accountID: accountID)
        configuration.ignoresViewportScaleLimits = true
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: URL(string: appUsesEnglish ? "https://expotion.tech/en/app_support" : "https://expotion.tech/app_support")!, timeoutInterval: 25))
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.navigationDelegate = nil
        uiView.stopLoading()
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let page: SupportPage
        init(page: SupportPage) { self.page = page }

        private func isSupportPage(_ url: URL) -> Bool {
            url.scheme == "https" && url.host == "expotion.tech" && (url.port ?? 443) == 443
                && ["/app_support", "/app_support/", "/en/app_support", "/en/app_support/"].contains(url.path)
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url else { return .cancel }
            if action.targetFrame?.isMainFrame == false { return .allow }
            if isSupportPage(url), action.targetFrame != nil { return .allow }
            if action.navigationType == .linkActivated, ["https", "mailto"].contains(url.scheme) {
                await UIApplication.shared.open(url)
            } else if action.targetFrame?.isMainFrame == true {
                page.failed = true
            }
            return .cancel
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            page.loading = false
            guard let url = webView.url, isSupportPage(url) else { return }
            // Let the site's own handler wait for LibreDesk and show its fallback form.
            webView.evaluateJavaScript("document.querySelector('#open-chat')?.click()")
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { page.failed = true }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { page.failed = true }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { page.failed = true }
    }
}
