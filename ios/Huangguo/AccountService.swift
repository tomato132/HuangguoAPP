import Foundation

@MainActor
final class AccountService {
    private let store: AppStore
    private let session: URLSession
    private let baseURL = URL(string: "https://parseapi.back4app.com/")!
    private let applicationId = "mJVKiLnwCciwvrsGqCyDcWgzfbZ6Zpp0C3HtJ4M1"
    private let clientKey = "tmlaXJwXPhgUzX9J4o8smHjgAoxc6mqVUWFmblF3"
    private let defaults: UserDefaults

    init(store: AppStore, defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        session = URLSession(configuration: .ephemeral)
    }

    private var token: String? { KeychainStore.read("session-token") }
    private var userId: String? { defaults.string(forKey: "account-user-id").nilIfEmpty }

    func execute(action: String, args: JSONObject) async throws -> Any {
        switch action {
        case "account": return profile()
        case "login": return try await login(args)
        case "register": return try await register(args)
        case "change-password": return try await changePassword(args)
        case "logout": try await logout(); return profile()
        case "sync": return try await sync()
        case "choose-avatar": throw BridgeError.message("当前 iOS 核心版暂不支持头像上传")
        default: throw BridgeError.message("未知账号请求")
        }
    }

    private func profile() -> JSONObject {
        guard token != nil, let userId else {
            store.activateUser("")
            return ["loggedIn": false]
        }
        store.activateUser(userId)
        return [
            "loggedIn": true,
            "username": defaults.string(forKey: "account-username") ?? "",
            "userId": userId
        ]
    }

    private func validate(_ args: JSONObject) throws -> (username: String, password: String) {
        let username = JSONSupport.string(args["username"])
        let password = JSONSupport.string(args["password"])
        guard username.range(of: #"^[A-Za-z0-9_]{3,24}$"#, options: .regularExpression) != nil else {
            throw BridgeError.message("账号需为 3–24 位字母、数字或下划线")
        }
        guard password.count >= 8 else { throw BridgeError.message("密码至少需要 8 位") }
        return (username, password)
    }

    private func login(_ args: JSONObject) async throws -> JSONObject {
        let input = try validate(args)
        do {
            let response = try await request("login", method: "POST", body: ["username": input.username, "password": input.password])
            return try accept(response)
        } catch let error as BridgeError {
            if case .message(let message) = error, message.contains("101") {
                throw BridgeError.message("账号不存在或密码错误，请检查后重试")
            }
            throw error
        }
    }

    private func register(_ args: JSONObject) async throws -> JSONObject {
        let input = try validate(args)
        do {
            let response = try await request("users", method: "POST", body: ["username": input.username, "password": input.password])
            return try accept(response)
        } catch let error as BridgeError {
            if case .message(let message) = error, message.contains("119") {
                throw BridgeError.message("当前无法注册，请联系管理员检查账号创建权限")
            }
            throw error
        }
    }

    private func accept(_ response: JSONObject) throws -> JSONObject {
        guard let token = JSONSupport.string(response["sessionToken"]).nilIfEmpty,
              let userId = JSONSupport.string(response["objectId"]).nilIfEmpty else {
            throw BridgeError.message("账号服务未返回有效会话")
        }
        KeychainStore.save(token, key: "session-token")
        defaults.set(userId, forKey: "account-user-id")
        defaults.set(JSONSupport.string(response["username"]), forKey: "account-username")
        store.activateUser(userId)
        return profile()
    }

    private func changePassword(_ args: JSONObject) async throws -> JSONObject {
        guard let userId, let username = defaults.string(forKey: "account-username") else {
            throw BridgeError.message("请先登录账号")
        }
        let old = JSONSupport.string(args["oldPassword"])
        let new = JSONSupport.string(args["newPassword"])
        if old.isEmpty { throw BridgeError.message("请输入旧密码") }
        if new.count < 8 { throw BridgeError.message("新密码至少需要 8 位") }
        if old == new { throw BridgeError.message("新密码不能与旧密码相同") }
        _ = try await request("login", method: "POST", body: ["username": username, "password": old])
        _ = try await request("users/\(userId)", method: "PUT", body: ["password": new])
        return try await login(["username": username, "password": new])
    }

    private func logout() async throws {
        if token != nil { _ = try? await request("logout", method: "POST") }
        KeychainStore.delete("session-token")
        defaults.removeObject(forKey: "account-user-id")
        defaults.removeObject(forKey: "account-username")
        store.activateUser("")
    }

    private func sync() async throws -> JSONObject {
        guard let userId else { return ["loggedIn": false] }
        let local = try store.cloudSnapshot()
        let pointer: JSONObject = ["__type": "Pointer", "className": "_User", "objectId": userId]
        let whereText = try JSONSupport.text(from: ["owner": pointer])
        var components = URLComponents(url: baseURL.appendingPathComponent("classes/UserLibrary"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "where", value: whereText),
            URLQueryItem(name: "order", value: "-updatedAt"),
            URLQueryItem(name: "limit", value: "1")
        ]
        let found = try await request(components.url!.path, query: components.queryItems)
        let record = JSONSupport.array(found["results"]).first.flatMap { $0 as? JSONObject }
        let remote = parsePayload(JSONSupport.string(record?["payload"]))
        let merged = merge(local: local, remote: remote)
        store.applyCloudSnapshot(merged)
        let payload = try JSONSupport.text(from: merged)
        let body: JSONObject = [
            "owner": pointer,
            "payload": payload,
            "ACL": [userId: ["read": true, "write": true]]
        ]
        if let objectId = JSONSupport.string(record?["objectId"]).nilIfEmpty {
            _ = try await request("classes/UserLibrary/\(objectId)", method: "PUT", body: body)
        } else {
            _ = try await request("classes/UserLibrary", method: "POST", body: body)
        }
        return ["loggedIn": true, "synced": true]
    }

    private func parsePayload(_ text: String) -> JSONObject {
        guard let data = text.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data) as? JSONObject else { return [:] }
        return value
    }

    private func merge(local: JSONObject, remote: JSONObject) -> JSONObject {
        var result: JSONObject = [:]
        mergeGroup(&result, liveKey: "bookmarks", deleteKey: "bookmarkDeleted", timestamp: "addedAt", local: local, remote: remote)
        mergeGroup(&result, liveKey: "history", deleteKey: "historyDeleted", timestamp: "updatedAt", local: local, remote: remote)
        return result
    }

    private func mergeGroup(_ result: inout JSONObject, liveKey: String, deleteKey: String,
                            timestamp: String, local: JSONObject, remote: JSONObject) {
        let leftLive = JSONSupport.object(local[liveKey]), rightLive = JSONSupport.object(remote[liveKey])
        let leftDeleted = JSONSupport.object(local[deleteKey]), rightDeleted = JSONSupport.object(remote[deleteKey])
        var ids = Set(leftLive.keys)
        ids.formUnion(rightLive.keys)
        ids.formUnion(leftDeleted.keys)
        ids.formUnion(rightDeleted.keys)
        var live: JSONObject = [:], deleted: JSONObject = [:]
        for id in ids {
            let left = JSONSupport.object(leftLive[id]), right = JSONSupport.object(rightLive[id])
            let newest = right.isEmpty || JSONSupport.int(left[timestamp]) > JSONSupport.int(right[timestamp]) ? left : right
            let deletedAt = max(JSONSupport.int(leftDeleted[id]), JSONSupport.int(rightDeleted[id]))
            if deletedAt > 0 && deletedAt >= JSONSupport.int(newest[timestamp]) { deleted[id] = deletedAt }
            else if !newest.isEmpty { live[id] = newest }
        }
        result[liveKey] = live
        result[deleteKey] = deleted
    }

    private func request(_ path: String, method: String = "GET", body: JSONObject? = nil,
                         query: [URLQueryItem]? = nil) async throws -> JSONObject {
        var components = URLComponents()
        components.scheme = baseURL.scheme
        components.host = baseURL.host
        components.path = path.hasPrefix("/") ? path : "/" + path
        components.queryItems = query
        guard let url = components.url else { throw BridgeError.message("账号地址无效") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(applicationId, forHTTPHeaderField: "X-Parse-Application-Id")
        request.setValue(clientKey, forHTTPHeaderField: "X-Parse-Client-Key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue(token, forHTTPHeaderField: "X-Parse-Session-Token") }
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, response) = try await session.data(for: request)
        let object = JSONSupport.object(try? JSONSerialization.jsonObject(with: data))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = JSONSupport.int(object["code"])
            let message = JSONSupport.string(object["error"], default: "账号请求失败")
            throw BridgeError.message("\(message)（\(code)）")
        }
        return object
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
