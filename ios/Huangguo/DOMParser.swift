import WebKit

@MainActor
final class DOMParser: NSObject, WKNavigationDelegate {
    private let webView = WKWebView(frame: .zero)
    private var continuation: CheckedContinuation<Any, Error>?
    private var script = ""
    private var queue: Task<Void, Never>?

    override init() {
        super.init()
        webView.navigationDelegate = self
    }

    func evaluate(html: String, baseURL: URL, script: String) async throws -> Any {
        let previous = queue
        let task = Task<Any, Error> { @MainActor [weak self] in
            await previous?.value
            guard let self else { throw BridgeError.message("解析器已释放") }
            return try await self.perform(html: html, baseURL: baseURL, script: script)
        }
        queue = Task { _ = await task.result }
        return try await task.value
    }

    private func perform(html: String, baseURL: URL, script: String) async throws -> Any {
        self.script = script
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            webView.loadHTMLString(html, baseURL: baseURL)
        }
    }

    private func resume(with result: Result<Any, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        switch result {
        case .success(let value): continuation.resume(returning: value)
        case .failure(let error): continuation.resume(throwing: error)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.evaluateJavaScript(script) { [weak self] result, error in
            Task { @MainActor in
                if let error {
                    self?.resume(with: .failure(error))
                } else if let result {
                    self?.resume(with: .success(result))
                } else {
                    self?.resume(with: .failure(BridgeError.message("页面解析没有返回结果")))
                }
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        resume(with: .failure(error))
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        resume(with: .failure(error))
    }
}
