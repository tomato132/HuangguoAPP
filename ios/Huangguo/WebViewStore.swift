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
    @Published var detailMode = false
    @Published var backEnabled = true
    @Published var playbackRequest: PlaybackRequest?
    @Published var isDark = false
    @Published var windowInset = 0.0

    let repository: SiteRepository
    let appStore: AppStore
    let account: AccountService
    let covers: CoverService
    private(set) var bridge: NativeBridge!
    weak var webView: WKWebView?

    init() {
        let repository = try! SiteRepository()
        let appStore = try! AppStore()
        let covers = try! CoverService(repository: repository)
        self.repository = repository
        self.appStore = appStore
        self.account = AccountService(store: appStore)
        self.covers = covers
        bridge = NativeBridge(store: self, repository: repository, appStore: appStore,
                              account: account, covers: covers)
    }

    func attach(_ webView: WKWebView) { self.webView = webView }

    func home() {
        load(URLRequest(url: URL(string: "huangguo://app/app.html")!))
    }

    func reload() {
        loadError = nil
        if webView?.url == nil { home() }
        else { isLoading = true; webView?.reload() }
    }

    func stop() {
        webView?.stopLoading()
        isLoading = false
    }

    func goBack() {
        guard let webView else { return }
        webView.evaluateJavaScript("window.hgBack ? window.hgBack() : false") { result, _ in
            if result as? Bool != true && webView.canGoBack { webView.goBack() }
        }
    }

    func goForward() { if canGoForward { webView?.goForward() } }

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
        title.flatMap { $0.isEmpty ? nil : $0 }.map { self.title = $0 }
        isLoading = loading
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
