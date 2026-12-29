import Foundation

enum AppConfiguration {
    static let displayName = "黄果短剧"
    static let homeURL = URL(string: "https://d2f1636icqru0f.cloudfront.net/")!

    enum ConfigurationError: LocalizedError {
        case invalidHomepage

        var errorDescription: String? { "首页地址无效，只支持完整的 HTTPS 地址。" }
    }

    static func validatedHomeURL(from value: String) throws -> URL {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              let url = components.url else {
            throw ConfigurationError.invalidHomepage
        }
        return url
    }
}
