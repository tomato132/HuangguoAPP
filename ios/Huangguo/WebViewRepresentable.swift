import SwiftUI
import WebKit

struct WebViewRepresentable: UIViewRepresentable {
    let store: WebViewStore

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
        context.coordinator.webView = webView
        context.coordinator.observe(webView)
        store.attach(webView)
        store.home()
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.invalidate()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        let store: WebViewStore
        weak var webView: WKWebView?
        private var observations: [NSKeyValueObservation] = []
        private var didRecoverProcess = false

        init(store: WebViewStore) {
            self.store = store
        }

        func observe(_ webView: WKWebView) {
            observations = [
                observe(webView, keyPath: \.estimatedProgress),
                observe(webView, keyPath: \.canGoBack),
                observe(webView, keyPath: \.canGoForward),
                observe(webView, keyPath: \.title),
                observe(webView, keyPath: \.isLoading)
            ]
        }

        private func observe<Value>(
            _ webView: WKWebView,
            keyPath: KeyPath<WKWebView, Value>
        ) -> NSKeyValueObservation {
            webView.observe(keyPath) { [weak self] webView, _ in
                Task { @MainActor in
                    self?.publish(webView)
                }
            }
        }

        private func publish(_ webView: WKWebView) {
            store.update(progress: webView.estimatedProgress,
                         canGoBack: webView.canGoBack,
                         canGoForward: webView.canGoForward,
                         title: webView.title,
                         loading: webView.isLoading)
        }

        func invalidate() {
            observations.forEach { $0.invalidate() }
            observations = []
            webView?.navigationDelegate = nil
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else {
                if UIApplication.shared.canOpenURL(url) {
                    UIApplication.shared.open(url)
                }
                decisionHandler(.cancel)
                return
            }
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            didRecoverProcess = false
            store.finish()
            store.update(progress: 1,
                         canGoBack: webView.canGoBack,
                         canGoForward: webView.canGoForward,
                         title: webView.title,
                         loading: false)
        }

        func webView(_ webView: WKWebView,
                     didFail navigation: WKNavigation!,
                     withError error: Error) {
            store.fail(error)
        }

        func webView(_ webView: WKWebView,
                     didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            store.fail(error)
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationResponse: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if let response = navigationResponse.response as? HTTPURLResponse,
               navigationResponse.isForMainFrame,
               response.statusCode >= 400 {
                store.failHTTP(statusCode: response.statusCode)
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            if didRecoverProcess {
                let error = NSError(
                    domain: NSURLErrorDomain,
                    code: NSURLErrorCannotParseResponse,
                    userInfo: [NSLocalizedDescriptionKey: "网页引擎异常退出，请重试。"]
                )
                store.fail(error)
            } else {
                didRecoverProcess = true
                webView.reload()
            }
        }
    }
}
