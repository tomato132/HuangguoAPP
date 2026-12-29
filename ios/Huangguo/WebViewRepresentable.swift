import SwiftUI
import WebKit

struct WebViewRepresentable: UIViewRepresentable {
    let store: WebViewStore

    func makeCoordinator() -> Coordinator { Coordinator(store: store) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.setURLSchemeHandler(AssetSchemeHandler(covers: store.covers), forURLScheme: "huangguo")
        let shim = """
        window.AndroidHost = {
          request(id, action, argsText) {
            window.webkit.messageHandlers.androidHost.postMessage({id, action, argsText});
          },
          setDetailMode(enabled) {
            window.webkit.messageHandlers.nativeState.postMessage({type:'detail', enabled:!!enabled});
          },
          setBackEnabled(enabled) {
            window.webkit.messageHandlers.nativeState.postMessage({type:'back', enabled:!!enabled});
          }
        };
        window.HotRuntime = {revision:-1, version:'内置', bootId:'ios', theme:{}};
        """
        let script = WKUserScript(source: shim, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        configuration.userContentController.addUserScript(script)
        configuration.userContentController.add(context.coordinator, name: "androidHost")
        configuration.userContentController.add(context.coordinator, name: "nativeState")

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
        webView.isOpaque = false
        webView.underPageBackgroundColor = store.isDark ? UIColor(red: 0.09, green: 0.11, blue: 0.11, alpha: 1) : UIColor(red: 0.96, green: 0.95, blue: 0.91, alpha: 1)
        context.coordinator.observe(webView)
        store.attach(webView)
        store.home()
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        webView.underPageBackgroundColor = store.isDark ? UIColor(red: 0.09, green: 0.11, blue: 0.11, alpha: 1) : UIColor(red: 0.96, green: 0.95, blue: 0.91, alpha: 1)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.invalidate()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "androidHost")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "nativeState")
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let store: WebViewStore
        private var observations: [NSKeyValueObservation] = []

        init(store: WebViewStore) { self.store = store }

        func observe(_ webView: WKWebView) {
            observations = [
                observe(webView, keyPath: \.estimatedProgress),
                observe(webView, keyPath: \.canGoBack),
                observe(webView, keyPath: \.canGoForward),
                observe(webView, keyPath: \.title),
                observe(webView, keyPath: \.isLoading)
            ]
        }

        private func observe<Value>(_ webView: WKWebView,
                                    keyPath: KeyPath<WKWebView, Value>) -> NSKeyValueObservation {
            webView.observe(keyPath) { [weak self] webView, _ in
                Task { @MainActor in
                    self?.store.update(progress: webView.estimatedProgress,
                                       canGoBack: webView.canGoBack,
                                       canGoForward: webView.canGoForward,
                                       title: webView.title,
                                       loading: webView.isLoading)
                }
            }
        }

        func invalidate() {
            observations.forEach { $0.invalidate() }
            observations = []
        }

        func userContentController(_ controller: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            if message.name == "androidHost", let body = message.body as? JSONObject {
                store.bridge.handle(id: JSONSupport.string(body["id"]),
                                    action: JSONSupport.string(body["action"]),
                                    argsText: JSONSupport.string(body["argsText"], default: "{}"),
                                    webView: message.webView!)
            } else if message.name == "nativeState", let body = message.body as? JSONObject {
                let enabled = JSONSupport.bool(body["enabled"])
                switch JSONSupport.string(body["type"]) {
                case "detail": store.bridge.setDetailMode(enabled)
                case "back": store.bridge.setBackEnabled(enabled)
                default: break
                }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            store.finish()
            store.windowInset = webView.safeAreaInsets.top
            store.update(progress: 1, canGoBack: webView.canGoBack,
                         canGoForward: webView.canGoForward, title: webView.title, loading: false)
            let dark = store.isDark ? "true" : "false"
            webView.evaluateJavaScript("window.hgTheme && window.hgTheme(\(dark)); window.hgWindowInsets && window.hgWindowInsets(\(webView.safeAreaInsets.top));") { _, _ in }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            store.fail(error)
        }

        func webView(_ webView: WKWebView,
                     didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            store.fail(error)
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationResponse: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if let response = navigationResponse.response as? HTTPURLResponse,
               navigationResponse.isForMainFrame, response.statusCode >= 400 {
                store.failHTTP(statusCode: response.statusCode)
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url,
                  let scheme = url.scheme?.lowercased() else {
                decisionHandler(.cancel)
                return
            }
            if ["http", "https", "huangguo"].contains(scheme) {
                if navigationAction.targetFrame == nil && navigationAction.navigationType == .linkActivated {
                    webView.load(navigationAction.request)
                    decisionHandler(.cancel)
                } else {
                    decisionHandler(.allow)
                }
            } else {
                if UIApplication.shared.canOpenURL(url) { UIApplication.shared.open(url) }
                decisionHandler(.cancel)
            }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            store.fail(NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotParseResponse,
                               userInfo: [NSLocalizedDescriptionKey: "网页引擎异常退出，请重试。"]))
        }
    }
}
