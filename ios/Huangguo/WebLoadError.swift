import Foundation

struct WebLoadError: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let message: String

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.title == rhs.title && lhs.message == rhs.message
    }

    static func from(_ error: Error) -> Self? {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return nil
        }
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorNotConnectedToInternet {
            return Self(title: "网络不可用", message: "请检查网络连接后重试。")
        }
        let description = nsError.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        return Self(title: "页面加载失败", message: description.isEmpty ? "请稍后重试。" : description)
    }

    static func http(statusCode: Int) -> Self {
        Self(title: "站点暂时不可用", message: "服务器返回 \(statusCode)，请稍后重试。")
    }
}
