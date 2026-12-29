import Foundation
import WebKit

@MainActor
final class SiteRepository {
    private(set) var profile: SiteProfile
    private let parser = DOMParser()
    private let session: URLSession
    private let defaults: UserDefaults
    private var parserSource = ""
    private var coverConfigCache: (value: JSONObject, at: Date)?

    init(defaults: UserDefaults = .standard) throws {
        self.defaults = defaults
        let base = try SiteProfile.load()
        let custom = defaults.string(forKey: "custom-site-origin") ?? ""
        profile = custom.isEmpty ? base : base.withOrigin(custom)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 25
        configuration.timeoutIntervalForResource = 30
        session = URLSession(configuration: configuration)
        if let url = Bundle.main.url(forResource: "native-parser", withExtension: "js", subdirectory: "WebAssets")
            ?? Bundle.main.url(forResource: "native-parser", withExtension: "js") {
            parserSource = try String(contentsOf: url, encoding: .utf8)
        }
        if parserSource.isEmpty { throw BridgeError.message("页面解析器缺失") }
    }

    var activeOrigin: String { profile.origin }

    func execute(action: String, args: JSONObject) async throws -> Any {
        switch action {
        case "home": return try await home()
        case "category": return try await category(id: JSONSupport.string(args["id"]), page: JSONSupport.int(args["page"], default: 1))
        case "recommend": return try await recommend(page: JSONSupport.int(args["page"], default: 1), newest: false)
        case "newest": return try await recommend(page: JSONSupport.int(args["page"], default: 1), newest: true)
        case "topics": return try await topics()
        case "topic": return try await topic(slug: JSONSupport.string(args["slug"]), page: JSONSupport.int(args["page"], default: 1))
        case "rank": return try await rank(kind: JSONSupport.string(args["rank"], default: "hot"))
        case "original": return try await original(path: JSONSupport.string(args["path"]), page: JSONSupport.int(args["page"], default: 1))
        case "search": return try await search(term: JSONSupport.string(args["query"]))
        case "detail": return try await detail(id: JSONSupport.string(args["id"]))
        case "episode": return try await episode(id: JSONSupport.string(args["id"]), number: JSONSupport.int(args["episode"], default: 1), pageURL: JSONSupport.string(args["url"]))
        case "feed-pool": return try await feedPool()
        case "tags": return try await tags()
        case "tag-list": return try await tagListing(slug: JSONSupport.string(args["slug"]), page: JSONSupport.int(args["page"], default: 1))
        case "cover-fast-config": return try await coverFastConfig(refresh: JSONSupport.bool(args["refresh"]))
        case "site-origin": return originStatus()
        case "set-site-origin": return try setOrigin(JSONSupport.string(args["origin"]))
        case "auto-site": return autoSiteStatus()
        case "discover-sites": return try await discoverSites()
        default: throw BridgeError.message("未知内容请求：\(action)")
        }
    }

    private func absoluteURL(_ path: String) throws -> URL {
        if path.isEmpty || path.hasPrefix("//") { throw BridgeError.message("无效路径") }
        guard let base = URL(string: profile.origin),
              let url = URL(string: path, relativeTo: base)?.absoluteURL,
              url.scheme?.lowercased() == "https" else {
            throw BridgeError.message("无效站点地址")
        }
        return url
    }

    private func fetch(_ url: URL) async throws -> Data {
        guard url.scheme?.lowercased() == "https" else { throw BridgeError.message("仅支持 HTTPS") }
        var request = URLRequest(url: url)
        for (key, value) in profile.headers() { request.setValue(value, forHTTPHeaderField: key) }
        request.setValue("text/html,application/xhtml+xml,application/json,*/*;q=0.8", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw BridgeError.message("站点响应无效") }
        guard (200..<300).contains(http.statusCode) else {
            throw BridgeError.message("站点请求失败（\(http.statusCode)）")
        }
        if data.count < 50 { throw BridgeError.message("站点暂时返回空页面") }
        return data
    }

    private func page(_ path: String) async throws -> (html: String, url: URL) {
        let url = try absoluteURL(path)
        let data = try await fetch(url)
        guard let html = String(data: data, encoding: .utf8) else { throw BridgeError.message("页面编码无效") }
        return (html, url)
    }

    private func parse(_ path: String, function: String, arguments: [Any]) async throws -> JSONObject {
        let page = try await page(path)
        return try await parse(page: page, function: function, arguments: arguments)
    }

    private func parse(page: (html: String, url: URL), function: String, arguments: [Any]) async throws -> JSONObject {
        let argumentsText = try arguments.map { try JSONSupport.text(from: $0) }.joined(separator: ",")
        let script = "\(parserSource)\nwindow.HGNative.\(function)(\(argumentsText));"
        let value = try await parser.evaluate(html: page.html, baseURL: page.url, script: script)
        guard let result = value as? JSONObject else { throw BridgeError.message("页面解析结果无效") }
        return result
    }

    private func home() async throws -> JSONObject {
        var result = try await parse(profile.route("home"), function: "home", arguments: [profile.root])
        async let hot = try? rank(kind: "hot")
        async let recommended = try? recommend(page: 1, newest: false)
        async let newest = try? recommend(page: 1, newest: true)
        if let hot = await hot { result["homepageHot"] = hot["items"] }
        else { result["homepageHot"] = result["homepageHotSection"] ?? [] }
        if let recommended = await recommended { result["recommend"] = recommended }
        else { result["recommend"] = ["items": result["items"] ?? [], "nextPage": NSNull()] }
        if let newest = await newest { result["newest"] = newest }
        else { result["newest"] = ["items": [], "nextPage": NSNull()] }
        if JSONSupport.array(result["featured"]).isEmpty && JSONSupport.array(result["items"]).isEmpty {
            throw BridgeError.message("首页内容暂时不可用")
        }
        return result
    }

    private func category(id: String, page: Int) async throws -> JSONObject {
        guard profile.categoryAllowed(id), (1...100).contains(page) else { throw BridgeError.message("无效分类") }
        let route = try profile.route(page == 1 ? "category" : "categoryPage", replacements: ["category": id, "page": String(page)])
        let result = try await parse(route, function: "listing", arguments: [profile.root, page, id])
        if JSONSupport.array(result["items"]).isEmpty { throw BridgeError.message("分类内容暂时不可用") }
        return result
    }

    private func recommend(page: Int, newest: Bool) async throws -> JSONObject {
        guard page >= 1 else { throw BridgeError.message("无效页码") }
        let name = newest ? "newest" : "recommend"
        let route = try profile.route(page == 1 ? name : "\(name)Page", replacements: ["page": String(page)])
        return try await parse(route, function: "listing", arguments: [profile.root, page, ""])
    }

    private func topics() async throws -> JSONObject {
        return try await parse(profile.route("topics"), function: "topics", arguments: [profile.root])
    }

    private func topic(slug: String, page: Int) async throws -> JSONObject {
        guard slug.range(of: #"^[A-Za-z0-9%_.-]{1,80}$"#, options: .regularExpression) != nil, (1...50).contains(page) else {
            throw BridgeError.message("无效专题")
        }
        let route = try profile.route(page == 1 ? "topic" : "topicPage", replacements: ["slug": slug, "page": String(page)])
        var result = try await parse(route, function: "topic", arguments: [profile.root, page])
        result["slug"] = slug
        return result
    }

    private func rank(kind: String) async throws -> JSONObject {
        guard ["hot", "recommend", "potential"].contains(kind) else { throw BridgeError.message("无效榜单") }
        let route = try profile.route("ranks", replacements: ["kind": kind])
        return try await parse(route, function: "rank", arguments: [profile.root, kind])
    }

    private func original(path requestedPath: String, page: Int) async throws -> JSONObject {
        guard (1...100).contains(page) else { throw BridgeError.message("无效页码") }
        let path: String
        if requestedPath.isEmpty {
            path = try profile.route(page == 1 ? "original" : "originalPage", replacements: ["page": String(page)])
        } else {
            path = requestedPath
        }
        return try await parse(path, function: "original", arguments: [profile.root, path, page])
    }

    private func search(term: String) async throws -> JSONObject {
        let query = String(term.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        if query.isEmpty { return ["items": [], "nextPage": NSNull()] }
        guard let escaped = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            throw BridgeError.message("搜索内容无效")
        }
        let route = try profile.route("search", replacements: ["query": escaped])
        return try await parse(route, function: "listing", arguments: [profile.root, 1, ""])
    }

    private func detail(id: String) async throws -> JSONObject {
        guard id.range(of: #"^\d+$"#, options: .regularExpression) != nil else { throw BridgeError.message("无效剧集") }
        let route = try profile.route("detail", replacements: ["id": id])
        return try await parse(route, function: "detail", arguments: [profile.root, id])
    }

    private func episode(id: String, number: Int, pageURL: String) async throws -> JSONObject {
        guard id.range(of: #"^\d+$"#, options: .regularExpression) != nil, number >= 1 else {
            throw BridgeError.message("无效选集")
        }
        let path = pageURL.isEmpty
            ? try profile.route(number == 1 ? "episodeFirst" : "episode", replacements: ["id": id, "episode": String(number)])
            : pageURL
        var result = try await parse(path, function: "episode", arguments: [profile.root, id, number])
        var source = JSONSupport.string(result["source"])
        if !source.hasPrefix("https://") {
            let payload = try await playbackPayload(id: id, number: number)
            let streams = JSONSupport.object(payload["streams"])
            source = JSONSupport.string(streams["main"]).nilIfEmpty ?? JSONSupport.string(streams["preview"])
            if source.hasPrefix("//") { source = "https:\(source)" }
            let cdn = JSONSupport.object(payload["cdn"])
            if !cdn.isEmpty {
                result["cdnAuthKey"] = JSONSupport.string(cdn["authKey"], default: JSONSupport.string(result["cdnAuthKey"]))
                result["cdnAuthValue"] = JSONSupport.string(cdn["authValue"], default: JSONSupport.string(result["cdnAuthValue"]))
                result["cdnApp"] = JSONSupport.string(cdn["app"], default: JSONSupport.string(result["cdnApp"]))
            }
        }
        guard source.hasPrefix("https://") else { throw BridgeError.message("未取得有效播放地址") }
        result["source"] = source
        result["origin"] = profile.origin
        return result
    }

    private func playbackPayload(id: String, number: Int) async throws -> JSONObject {
        let url = try absoluteURL("/api/videos/\(id)/episodes/\(number)/playback")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        for (key, value) in profile.headers() { request.setValue(value, forHTTPHeaderField: key) }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw BridgeError.message("播放接口请求失败")
        }
        let root = JSONSupport.object(try JSONSerialization.jsonObject(with: data))
        guard let payload = root["data"] as? JSONObject else {
            throw BridgeError.message(JSONSupport.string(root["msg"], default: "播放接口返回异常"))
        }
        return payload
    }

    private func feedPool() async throws -> JSONObject {
        var output: JSONArray = []
        var seen = Set<String>()
        for source in [try? await rank(kind: "hot"), try? await recommend(page: 1, newest: true)] {
            for case let item as JSONObject in JSONSupport.array(source?["items"]) {
                let id = JSONSupport.string(item["id"])
                if id.isEmpty || seen.contains(id) { continue }
                seen.insert(id)
                output.append([
                    "id": id, "title": JSONSupport.string(item["title"]),
                    "cover": JSONSupport.string(item["cover"]),
                    "episodeLabel": JSONSupport.string(item["episodeLabel"]),
                    "score": JSONSupport.string(item["score"])
                ])
            }
        }
        if output.isEmpty { throw BridgeError.message("推荐池暂时不可用") }
        return ["items": output]
    }

    private func tags() throws -> JSONObject {
        let url = Bundle.main.url(forResource: "tags", withExtension: "json", subdirectory: "WebAssets")
            ?? Bundle.main.url(forResource: "tags", withExtension: "json")
        guard let url, let data = try? Data(contentsOf: url),
              let items = try JSONSerialization.jsonObject(with: data) as? JSONArray else {
            throw BridgeError.message("标签配置缺失")
        }
        return ["items": items]
    }

    private func tagListing(slug: String, page: Int) async throws -> JSONObject {
        guard slug.range(of: #"^[a-z0-9-]{1,80}$"#, options: .regularExpression) != nil, (1...500).contains(page) else {
            throw BridgeError.message("无效标签或页码")
        }
        let route = try profile.route(page == 1 ? "tag" : "tagPage", replacements: ["slug": slug, "page": String(page)])
        return try await parse(route, function: "listing", arguments: [profile.root, page, ""])
    }

    private func coverFastConfig(refresh: Bool) async throws -> JSONObject {
        if !refresh, let cache = coverConfigCache, Date().timeIntervalSince(cache.at) < 600 { return cache.value }
        let root = try await parse(profile.route("home"), function: "coverDelivery", arguments: [])
        let webp = JSONSupport.object(root["webp"])
        var result = profile.cover
        result["origin"] = profile.origin
        result["webpBase"] = JSONSupport.string(webp["base"])
        result["webpHosts"] = JSONSupport.array(webp["hosts"])
        coverConfigCache = (result, Date())
        return result
    }

    private func originStatus() -> JSONObject {
        let custom = defaults.string(forKey: "custom-site-origin") ?? ""
        return [
            "custom": custom.isEmpty ? NSNull() : custom,
            "current": profile.origin,
            "resolved": NSNull(),
            "status": custom.isEmpty ? NSNull() : "saved",
            "runtime": ["active": profile.origin, "defaults": profile.defaultOrigins],
            "diag": ""
        ]
    }

    private func setOrigin(_ raw: String) throws -> Bool {
        let value = try SiteProfile.validatedOrigin(raw)
        if value.isEmpty {
            defaults.removeObject(forKey: "custom-site-origin")
            profile = try SiteProfile.load()
        } else {
            defaults.set(value, forKey: "custom-site-origin")
            profile = profile.withOrigin(value)
        }
        coverConfigCache = nil
        return true
    }

    private func autoSiteStatus() -> JSONObject {
        let custom = defaults.string(forKey: "custom-site-origin")
        return [
            "checking": false, "origin": profile.origin, "active": profile.origin,
            "manual": custom?.isEmpty == false ? custom! : NSNull(),
            "runtime": ["active": profile.origin], "throttled": false
        ]
    }

    private func discoverSites() async throws -> JSONObject {
        let origins = profile.defaultOrigins
        for origin in origins {
            do {
                let previous = profile
                profile = profile.withOrigin(origin)
                _ = try await fetch(absoluteURL("/"))
                coverConfigCache = nil
                return ["started": true, "origin": origin]
            } catch {
                profile = try SiteProfile.load()
            }
        }
        throw BridgeError.message("未发现可用站点")
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
