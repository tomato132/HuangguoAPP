import Combine
import Foundation
import WebKit

@MainActor
final class WebViewStore: ObservableObject {
    @Published private(set) var isLoading = false
    @Published private(set) var progress = 0.0
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var title = AppConfiguration.displayName
    @Published private(set) var loadError: WebLoadError?

    private weak var webView: WKWebView?

    func attach(_ webView: WKWebView) {
        self.webView = webView
    }

    func home() {
        load(URLRequest(url: AppConfiguration.homeURL))
    }

    func reload() {
        loadError = nil
        if webView?.url == nil {
            home()
        } else {
            isLoading = true
            webView?.reload()
        }
    }

    func stop() {
        webView?.stopLoading()
        isLoading = false
    }

    func goBack() {
        if canGoBack { webView?.goBack() }
    }

    func goForward() {
        if canGoForward { webView?.goForward() }
    }

    func load(_ request: URLRequest) {
        loadError = nil
        isLoading = true
        webView?.load(request)
    }

    func update(progress: Double, canGoBack: Bool, canGoForward: Bool,
                title: String?, loading: Bool) {
        self.progress = min(max(progress, 0), 1)
        self.canGoBack = canGoBack
        self.canGoForward = canGoForward
        if let title, !title.isEmpty {
            self.title = title
        } else {
            self.title = AppConfiguration.displayName
        }
        self.isLoading = loading
    }

    func finish() {
        isLoading = false
        loadError = nil
    }

    func fail(_ error: Error) {
        isLoading = false
        guard let mapped = WebLoadError.from(error) else { return }
        loadError = mapped
    }

    func failHTTP(statusCode: Int) {
        isLoading = false
        loadError = WebLoadError.http(statusCode: statusCode)
    }
}
