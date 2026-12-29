import Foundation

struct SiteProfile {
    let root: JSONObject
    let origin: String

    init(root: JSONObject, origin: String? = nil) {
        self.root = root
        self.origin = origin ?? JSONSupport.string(root["origin"])
    }

    static func load() throws -> SiteProfile {
        let url = Bundle.main.url(forResource: "site-default", withExtension: "json", subdirectory: "WebAssets")
            ?? Bundle.main.url(forResource: "site-default", withExtension: "json")
        guard let url, let data = try? Data(contentsOf: url),
              let root = try JSONSerialization.jsonObject(with: data) as? JSONObject else {
            throw BridgeError.message("站点配置缺失")
        }
        return SiteProfile(root: root)
    }

    var defaultOrigins: [String] {
        JSONSupport.array(root["defaultOrigins"]).map { JSONSupport.string($0) }.filter { !$0.isEmpty }
    }

    var cover: JSONObject { JSONSupport.object(root["cover"]) }
    var categories: [String] { JSONSupport.array(root["categories"]).map { JSONSupport.string($0) } }

    func selector(_ name: String) -> String {
        JSONSupport.string(JSONSupport.object(root["selectors"])[name])
    }

    func attribute(_ name: String) -> String {
        JSONSupport.string(JSONSupport.object(root["attributes"])[name])
    }

    func route(_ name: String, replacements: [String: String] = [:]) throws -> String {
        guard var path = JSONSupport.string(JSONSupport.object(root["routes"])[name]).nilIfEmpty else {
            throw BridgeError.message("当前站点配置不支持该页面")
        }
        for (key, value) in replacements {
            path = path.replacingOccurrences(of: "{\(key)}", with: value)
        }
        if path.contains("{") || path.contains("}") {
            throw BridgeError.message("站点路径参数不完整")
        }
        return path
    }

    func headers() -> [String: String] {
        var result: [String: String] = [:]
        for (key, value) in JSONSupport.object(root["headers"]) {
            result[key] = JSONSupport.string(value).replacingOccurrences(of: "{origin}", with: origin)
        }
        return result
    }

    func categoryAllowed(_ id: String) -> Bool { categories.contains(id) }
    func withOrigin(_ value: String) -> SiteProfile { SiteProfile(root: root, origin: value) }

    static func validatedOrigin(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "" }
        let value = trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") ? trimmed : "https://\(trimmed)"
        guard let components = URLComponents(string: value),
              components.scheme?.lowercased() == "https",
              let host = components.host, host.contains("."),
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              components.path.isEmpty || components.path == "/" else {
            throw BridgeError.message("地址无效，请输入有效的 HTTPS 域名")
        }
        let port = components.port.map { $0 == 443 ? "" : ":\($0)" } ?? ""
        return "https://\(host.lowercased())\(port)"
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
