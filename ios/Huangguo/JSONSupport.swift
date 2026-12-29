import Foundation

typealias JSONObject = [String: Any]
typealias JSONArray = [Any]

enum BridgeError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        if case .message(let value) = self { return value }
        return nil
    }
}

enum JSONSupport {
    static func object(from text: String) throws -> JSONObject {
        guard let data = text.data(using: .utf8),
              let value = try JSONSerialization.jsonObject(with: data) as? JSONObject else {
            throw BridgeError.message("请求参数格式错误")
        }
        return value
    }

    static func object(_ value: Any?) -> JSONObject {
        value as? JSONObject ?? [:]
    }

    static func array(_ value: Any?) -> JSONArray {
        value as? JSONArray ?? []
    }

    static func string(_ value: Any?, default fallback: String = "") -> String {
        guard let value, !(value is NSNull) else { return fallback }
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return fallback
    }

    static func int(_ value: Any?, default fallback: Int = 0) -> Int {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) ?? fallback }
        return fallback
    }

    static func bool(_ value: Any?, default fallback: Bool = false) -> Bool {
        if let number = value as? NSNumber { return number.boolValue }
        if let text = value as? String { return (text as NSString).boolValue }
        return fallback
    }

    static func double(_ value: Any?, default fallback: Double = 0) -> Double {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String { return Double(text) ?? fallback }
        return fallback
    }

    static func text(from value: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
        guard let text = String(data: data, encoding: .utf8) else {
            throw BridgeError.message("结果编码失败")
        }
        return text
    }

    static func milliseconds() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }
}
