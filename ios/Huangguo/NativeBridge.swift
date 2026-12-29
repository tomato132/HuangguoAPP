import UIKit
import WebKit

@MainActor
final class NativeBridge {
    private weak var store: WebViewStore?
    private let repository: SiteRepository
    private let appStore: AppStore
    private let account: AccountService
    private let covers: CoverService
    private let defaults: UserDefaults

    init(store: WebViewStore, repository: SiteRepository, appStore: AppStore,
         account: AccountService, covers: CoverService, defaults: UserDefaults = .standard) {
        self.store = store
        self.repository = repository
        self.appStore = appStore
        self.account = account
        self.covers = covers
        self.defaults = defaults
    }

    func handle(id: String, action: String, argsText: String, webView: WKWebView) {
        Task { @MainActor in
            do {
                let result = try await dispatch(action: action, argsText: argsText)
                try await callback(id: id, result: result, webView: webView)
            } catch {
                await reject(id: id, message: error.localizedDescription, webView: webView)
            }
        }
    }

    private func callback(id: String, result: Any, webView: WKWebView) async throws {
        let idText = try JSONSupport.text(from: id)
        let value = try JSONSupport.text(from: result)
        webView.evaluateJavaScript("window.NativeCallbacks.resolve(\(idText),\(value))") { _, _ in }
    }

    private func reject(id: String, message: String, webView: WKWebView) async {
        guard let idText = try? JSONSupport.text(from: id),
              let messageText = try? JSONSupport.text(from: message.isEmpty ? "请求失败" : message) else { return }
        webView.evaluateJavaScript("window.NativeCallbacks.reject(\(idText),\(messageText))") { _, _ in }
    }

    func setDetailMode(_ enabled: Bool) { store?.detailMode = enabled }
    func setBackEnabled(_ enabled: Bool) { store?.backEnabled = enabled }

    private func dispatch(action: String, argsText: String) async throws -> Any {
        let args = try JSONSupport.object(from: argsText)
        switch action {
        case "age-status": return defaults.bool(forKey: "adult-confirmed")
        case "confirm-age": defaults.set(true, forKey: "adult-confirmed"); return true
        case "theme": return store?.isDark ?? false
        case "screen-corners": return ["topLeft": 22, "topRight": 22, "bottomRight": 22, "bottomLeft": 22]
        case "window-insets": return store?.windowInset ?? 0
        case "app-version": return "0.2.0"
        case "hot-update-status": return ["enabled": false, "revision": -1, "version": "内置", "origin": repository.activeOrigin]
        case "check-hot-update": return ["enabled": false]
        case "apply-hot-update": return false
        case "hot-ready": return true
        case "account", "register", "login", "change-password", "logout", "sync", "choose-avatar":
            let result = try await account.execute(action: action, args: args)
            if ["login", "register"].contains(action) {
                Task { @MainActor in
                    _ = try? await self.account.execute(action: "sync", args: [:])
                    self.store?.webView?.evaluateJavaScript("window.hgCloudSynced && window.hgCloudSynced()") { _, _ in }
                }
            }
            return result
        case "cached", "library", "bookmark", "bookmark-state", "get-progress", "record-progress",
             "clear-history", "clear-bookmarks":
            return try appStore.execute(action: action, args: args)
        case "cover": return try await covers.coverURL(args: args)
        case "cache-stats": return [
            "video": 0, "covers": covers.cacheSizeBytes(), "meta": appStore.cacheSizeBytes()
        ]
        case "clear-content-cache":
            _ = try appStore.execute(action: action, args: args)
            try covers.clear()
            store?.webView?.evaluateJavaScript("window.hgCoversCleared && window.hgCoversCleared()") { _, _ in }
            return true
        case "open-player":
            store?.playbackRequest = PlaybackRequest(payload: args, isFeed: false, startIndex: 0)
            return true
        case "feed-open":
            store?.playbackRequest = PlaybackRequest(payload: args, isFeed: true,
                                                     startIndex: max(0, JSONSupport.int(args["index"])))
            return true
        case "feed-close":
            if store?.playbackRequest?.isFeed == true { store?.playbackRequest = nil }
            return true
        case "cached-update": return NSNull()
        case "check-update": return ["status": "none", "currentVersion": "0.2.0"]
        case "download-update": throw BridgeError.message("iOS 不支持 APK 下载安装")
        case "js-log": return true
        case "quit": return true
        default:
            let result = try await repository.execute(action: action, args: args)
            try saveCacheIfNeeded(action: action, args: args, result: result)
            return result
        }
    }

    private func saveCacheIfNeeded(action: String, args: JSONObject, result: Any) throws {
        guard let data = result as? JSONObject else { return }
        let key: String?
        switch action {
        case "home", "tags", "feed-pool", "topics": key = action
        case "category": key = "category:\(JSONSupport.string(args["id"])):\(JSONSupport.int(args["page"], default: 1))"
        case "tag-list": key = "tag:\(JSONSupport.string(args["slug"])):\(JSONSupport.int(args["page"], default: 1))"
        case "recommend", "newest": key = "\(action):\(JSONSupport.int(args["page"], default: 1))"
        case "topic": key = "topic:\(JSONSupport.string(args["slug"])):\(JSONSupport.int(args["page"], default: 1))"
        case "rank": key = "rank:\(JSONSupport.string(args["rank"], default: "hot"))"
        case "original": key = "original:\(JSONSupport.string(args["path"])):\(JSONSupport.int(args["page"], default: 1))"
        case "search": key = "search:\(JSONSupport.string(args["query"]))"
        case "detail": key = "detail:\(JSONSupport.string(args["id"]))"
        default: key = nil
        }
        if let key { try appStore.saveCache(key: key, data: data) }
    }
}
