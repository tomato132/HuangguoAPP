import CryptoKit
import Foundation

final class AppStore {
    private let defaults: UserDefaults
    private let fileManager: FileManager
    private let cacheDirectory: URL
    private let historyLimit = 50

    init(defaults: UserDefaults = .standard, fileManager: FileManager = .default,
         cacheDirectory: URL? = nil) throws {
        self.defaults = defaults
        self.fileManager = fileManager
        let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        self.cacheDirectory = cacheDirectory ?? caches.appendingPathComponent("content-cache-v1", isDirectory: true)
        try fileManager.createDirectory(at: self.cacheDirectory, withIntermediateDirectories: true)
    }

    private var activeUser: String { defaults.string(forKey: "activeUserId") ?? "" }
    private func scoped(_ key: String) -> String { activeUser.isEmpty ? key : "user:\(activeUser):\(key)" }

    private func readObject(_ key: String) -> JSONObject {
        guard let text = defaults.string(forKey: key), let data = text.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data) as? JSONObject else { return [:] }
        return value
    }

    private func writeObject(_ value: JSONObject, key: String) {
        guard let data = try? JSONSerialization.data(withJSONObject: value),
              let text = String(data: data, encoding: .utf8) else { return }
        defaults.set(text, forKey: key)
    }

    private func object(_ key: String) -> JSONObject { readObject(scoped(key)) }
    private func save(_ value: JSONObject, key: String) { writeObject(value, key: scoped(key)) }

    func activateUser(_ userId: String) {
        let current = activeUser
        guard current != userId else { return }
        if current.isEmpty && !userId.isEmpty {
            let prefix = "user:\(userId):"
            let bookmarks = mergeRecords(readObject("bookmarks"), readObject(prefix + "bookmarks"), timestamp: "addedAt")
            let progress = mergeRecords(readObject("progress"), readObject(prefix + "progress"), timestamp: "updatedAt")
            writeObject(bookmarks, key: prefix + "bookmarks")
            writeObject(progress, key: prefix + "progress")
            defaults.removeObject(forKey: "bookmarks")
            defaults.removeObject(forKey: "progress")
            defaults.removeObject(forKey: "bookmarkDeleted")
            defaults.removeObject(forKey: "historyDeleted")
        }
        defaults.set(userId, forKey: "activeUserId")
    }

    private func mergeRecords(_ first: JSONObject, _ second: JSONObject, timestamp: String) -> JSONObject {
        var merged = second
        for (key, value) in first {
            let incoming = JSONSupport.object(value)
            let existing = JSONSupport.object(merged[key])
            if existing.isEmpty || JSONSupport.int(incoming[timestamp]) > JSONSupport.int(existing[timestamp]) {
                merged[key] = incoming
            }
        }
        return merged
    }

    func execute(action: String, args: JSONObject) throws -> Any {
        switch action {
        case "cached": return try cached(key: JSONSupport.string(args["key"])) ?? NSNull()
        case "library": return try library()
        case "bookmark": return try toggleBookmark(JSONSupport.object(args))
        case "bookmark-state": return hasBookmark(JSONSupport.string(args["id"]))
        case "get-progress": return getProgress(id: JSONSupport.string(args["id"]), episode: JSONSupport.int(args["episode"], default: 1)) ?? NSNull()
        case "record-progress": try recordProgress(JSONSupport.object(args)); return true
        case "clear-history": clearHistory(); return true
        case "clear-bookmarks": clearBookmarks(); return true
        case "clear-content-cache": try clearCache(); return true
        case "meta-cache-size": return cacheSizeBytes()
        default: throw BridgeError.message("未知本地请求：\(action)")
        }
    }

    func saveCache(key: String, data: JSONObject) throws {
        let entry: JSONObject = ["at": JSONSupport.milliseconds(), "data": data]
        let payload = try JSONSerialization.data(withJSONObject: entry)
        try fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try payload.write(to: cacheURL(key), options: .atomic)
        try trimCache()
    }

    private func cached(key: String) throws -> JSONObject? {
        let url = cacheURL(key)
        guard let data = fileManager.contents(atPath: url.path),
              let entry = try? JSONSerialization.jsonObject(with: data) as? JSONObject else { return nil }
        let at = JSONSupport.double(entry["at"]) / 1000
        if Date().timeIntervalSince1970 - at > 7 * 86400 {
            try? fileManager.removeItem(at: url)
            return nil
        }
        try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return JSONSupport.object(entry["data"])
    }

    private func cacheURL(_ key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appendingPathComponent("\(digest).json")
    }

    func cacheSizeBytes() -> Int64 {
        guard let urls = try? fileManager.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        return urls.reduce(0) { total, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return total + Int64(size)
        }
    }

    private func trimCache() throws {
        let limit: Int64 = 16 * 1024 * 1024 * 85 / 100
        guard cacheSizeBytes() > limit else { return }
        let urls = try fileManager.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])
        let sorted = urls.sorted {
            let left = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let right = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return left < right
        }
        var size = cacheSizeBytes()
        for url in sorted where size > limit {
            let bytes = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            try? fileManager.removeItem(at: url)
            size -= bytes
        }
    }

    private func clearCache() throws {
        try? fileManager.removeItem(at: cacheDirectory)
        try fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    func toggleBookmark(_ input: JSONObject) throws -> Bool {
        let id = JSONSupport.string(input["id"])
        guard id.range(of: #"^\d+$"#, options: .regularExpression) != nil else { throw BridgeError.message("无效剧集") }
        var all = object("bookmarks")
        var deleted = object("bookmarkDeleted")
        if all[id] != nil {
            all.removeValue(forKey: id)
            deleted[id] = JSONSupport.milliseconds()
            save(all, key: "bookmarks")
            save(deleted, key: "bookmarkDeleted")
            return false
        }
        all[id] = [
            "id": id, "title": JSONSupport.string(input["title"]),
            "cover": JSONSupport.string(input["cover"]), "addedAt": JSONSupport.milliseconds()
        ]
        deleted.removeValue(forKey: id)
        save(all, key: "bookmarks")
        save(deleted, key: "bookmarkDeleted")
        return true
    }

    func hasBookmark(_ id: String) -> Bool { object("bookmarks")[id] != nil }

    func getProgress(id: String, episode: Int) -> JSONObject? {
        object("progress")["\(id):\(episode)"] as? JSONObject
    }

    func recordProgress(_ input: JSONObject) throws {
        let id = JSONSupport.string(input["id"])
        let episode = JSONSupport.int(input["episode"], default: 1)
        let position = JSONSupport.int(input["position"])
        let duration = JSONSupport.int(input["duration"])
        guard id.range(of: #"^\d+$"#, options: .regularExpression) != nil, episode > 0, duration > 0 else { return }
        var all = object("progress")
        all["\(id):\(episode)"] = [
            "id": id, "episode": episode,
            "title": JSONSupport.string(input["title"]), "cover": JSONSupport.string(input["cover"]),
            "position": max(0, min(position, duration)), "duration": duration,
            "completed": JSONSupport.bool(input["completed"]), "updatedAt": JSONSupport.milliseconds()
        ]
        save(all, key: "progress")
        trimProgress(&all)
        save(all, key: "progress")
    }

    private func trimProgress(_ all: inout JSONObject) {
        var latest: [String: Int] = [:]
        for case let item as JSONObject in all.values {
            let id = JSONSupport.string(item["id"])
            latest[id] = max(latest[id] ?? 0, JSONSupport.int(item["updatedAt"]))
        }
        guard latest.count > historyLimit else { return }
        let kept = Set(latest.sorted { $0.value > $1.value }.prefix(historyLimit).map(\.key))
        for (key, value) in all {
            if let item = value as? JSONObject, !kept.contains(JSONSupport.string(item["id"])) {
                all.removeValue(forKey: key)
            }
        }
    }

    func library() throws -> JSONObject {
        let bookmarks = object("bookmarks")
        let progress = object("progress")
        let saved = bookmarks.values.compactMap { $0 as? JSONObject }.sorted {
            JSONSupport.int($0["addedAt"]) > JSONSupport.int($1["addedAt"])
        }
        var latest: [String: JSONObject] = [:]
        for case let item as JSONObject in progress.values {
            if !JSONSupport.bool(item["completed"]) && JSONSupport.int(item["position"]) <= 5000 { continue }
            let id = JSONSupport.string(item["id"])
            let previous = latest[id]
            if previous == nil || JSONSupport.int(item["updatedAt"]) > JSONSupport.int(previous?["updatedAt"]) {
                latest[id] = item
            }
        }
        let recent = latest.values.sorted { JSONSupport.int($0["updatedAt"]) > JSONSupport.int($1["updatedAt"]) }
        return ["bookmarks": saved, "progress": recent]
    }

    func clearHistory() {
        var deleted = object("historyDeleted")
        for case let item as JSONObject in object("progress").values {
            deleted[JSONSupport.string(item["id"])] = JSONSupport.milliseconds()
        }
        defaults.removeObject(forKey: scoped("progress"))
        save(deleted, key: "historyDeleted")
    }

    func clearBookmarks() {
        var deleted = object("bookmarkDeleted")
        for key in object("bookmarks").keys { deleted[key] = JSONSupport.milliseconds() }
        defaults.removeObject(forKey: scoped("bookmarks"))
        save(deleted, key: "bookmarkDeleted")
    }

    func cloudSnapshot() throws -> JSONObject {
        let library = try library()
        var bookmarks: JSONObject = [:], history: JSONObject = [:]
        for case let item as JSONObject in JSONSupport.array(library["bookmarks"]) {
            bookmarks[JSONSupport.string(item["id"])] = item
        }
        for case let item as JSONObject in JSONSupport.array(library["progress"]) {
            history[JSONSupport.string(item["id"])] = item
        }
        return [
            "bookmarks": bookmarks, "history": history,
            "bookmarkDeleted": object("bookmarkDeleted"), "historyDeleted": object("historyDeleted")
        ]
    }

    func applyCloudSnapshot(_ merged: JSONObject) {
        save(JSONSupport.object(merged["bookmarks"]), key: "bookmarks")
        var progress = object("progress")
        let deleted = JSONSupport.object(merged["historyDeleted"])
        for (key, value) in progress {
            if let item = value as? JSONObject,
               JSONSupport.int(deleted[JSONSupport.string(item["id"])]) >= JSONSupport.int(item["updatedAt"]) {
                progress.removeValue(forKey: key)
            }
        }
        for (id, value) in JSONSupport.object(merged["history"]) {
            guard let item = value as? JSONObject else { continue }
            let key = "\(id):\(JSONSupport.int(item["episode"], default: 1))"
            if JSONSupport.int(item["updatedAt"]) >= JSONSupport.int(JSONSupport.object(progress[key])["updatedAt"]) {
                progress[key] = item
            }
        }
        trimProgress(&progress)
        save(progress, key: "progress")
        save(JSONSupport.object(merged["bookmarkDeleted"]), key: "bookmarkDeleted")
        save(deleted, key: "historyDeleted")
    }
}
