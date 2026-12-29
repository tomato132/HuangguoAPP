import Foundation
import WebKit

final class AssetSchemeHandler: NSObject, WKURLSchemeHandler {
    private let covers: CoverService

    init(covers: CoverService) {
        self.covers = covers
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        let url = urlSchemeTask.request.url!
        switch url.host {
        case "app":
            serveAsset(urlSchemeTask, path: url.path)
        case "cover":
            serveCover(urlSchemeTask, name: url.lastPathComponent)
        default:
            urlSchemeTask.didFailWithError(BridgeError.message("未知资源地址"))
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}

    private func serveAsset(_ task: any WKURLSchemeTask, path: String) {
        let relative = path.isEmpty || path == "/" ? "app.html" : String(path.dropFirst())
        guard !relative.contains(".."), !relative.hasPrefix("/"),
              let root = Bundle.main.resourceURL?.appendingPathComponent("WebAssets", isDirectory: true) else {
            task.didFailWithError(BridgeError.message("资源路径无效"))
            return
        }
        let url = root.appendingPathComponent(relative)
        guard let data = try? Data(contentsOf: url) else {
            task.didFailWithError(BridgeError.message("界面资源缺失"))
            return
        }
        complete(task, url: url, data: data)
    }

    private func serveCover(_ task: any WKURLSchemeTask, name: String) {
        guard let url = covers.file(named: name), let data = try? Data(contentsOf: url) else {
            task.didFailWithError(BridgeError.message("封面不存在"))
            return
        }
        complete(task, url: url, data: data)
    }

    private func complete(_ task: any WKURLSchemeTask, url: URL, data: Data) {
        let mime = url.pathExtension == "img" ? imageMIME(data) : mimeType(for: url.pathExtension.lowercased())
        let encoding = mime.hasPrefix("text/") || mime.contains("javascript") || mime.contains("json") || mime.contains("svg") ? "utf-8" : nil
        let response = URLResponse(url: task.request.url!, mimeType: mime,
                                   expectedContentLength: data.count, textEncodingName: encoding)
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    private func imageMIME(_ data: Data) -> String {
        let bytes = [UInt8](data.prefix(16))
        if bytes.starts(with: [0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        if bytes.starts(with: Array("GIF8".utf8)) { return "image/gif" }
        if bytes.starts(with: Array("RIFF".utf8)), bytes.count >= 12,
           Array(bytes[8..<12]) == Array("WEBP".utf8) { return "image/webp" }
        return "application/octet-stream"
    }

    private func mimeType(for extensionName: String) -> String {
        switch extensionName {
        case "html": return "text/html"
        case "css": return "text/css"
        case "js": return "text/javascript"
        case "json": return "application/json"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "gif": return "image/gif"
        case "img": return "image/*"
        default: return "application/octet-stream"
        }
    }
}
