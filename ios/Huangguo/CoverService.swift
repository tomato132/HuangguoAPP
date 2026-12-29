import CryptoKit
import Foundation

@MainActor
final class CoverService {
    private let repository: SiteRepository
    private let session: URLSession
    private let directory: URL
    private let fileManager: FileManager

    init(repository: SiteRepository, fileManager: FileManager = .default) throws {
        self.repository = repository
        self.fileManager = fileManager
        session = URLSession(configuration: .ephemeral)
        let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        directory = caches.appendingPathComponent("covers-v2", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func coverURL(args: JSONObject) async throws -> String {
        let value = JSONSupport.string(args["url"])
        if value.isEmpty { return "" }
        guard let url = URL(string: value), url.scheme == "https", url.host != nil else { return "" }
        let inline = JSONSupport.bool(args["inline"])
        let width = JSONSupport.int(args["width"], default: inline ? 720 : 360) >= 600 ? 720 : 360
        let file = try await cachedCover(url: url, width: width)
        if inline {
            let data = try Data(contentsOf: file)
            return "data:\(mime(for: file)) ;base64,".replacingOccurrences(of: " ", with: "") + data.base64EncodedString()
        }
        return "huangguo://cover/\(file.lastPathComponent)"
    }

    private func cachedCover(url: URL, width: Int) async throws -> URL {
        let fingerprint = "\(repository.activeOrigin):\(url.host ?? ""):\(url.path):w\(width)"
        let hash = SHA256.hash(data: Data(fingerprint.utf8)).map { String(format: "%02x", $0) }.joined().prefix(32)
        let existing = directory.appendingPathComponent("\(hash).img")
        if fileManager.fileExists(atPath: existing.path) {
            try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: existing.path)
            return existing
        }
        var request = URLRequest(url: url)
        for (key, value) in repository.profile.headers() { request.setValue(value, forHTTPHeaderField: key) }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw BridgeError.message("封面请求失败")
        }
        var decoded = data
        if mime(of: data) == nil {
            let key = JSONSupport.string(repository.profile.cover["key"])
            let iv = JSONSupport.string(repository.profile.cover["iv"])
            guard let decrypted = HGDecryptCBC(data, key, iv) else { throw BridgeError.message("封面解密失败") }
            decoded = decrypted
        }
        guard mime(of: decoded) != nil else { throw BridgeError.message("封面格式无效") }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try decoded.write(to: existing, options: .atomic)
        try trim()
        return existing
    }

    func file(named name: String) -> URL? {
        guard name.range(of: #"^[0-9a-f]{32}\.img$"#, options: .regularExpression) != nil else { return nil }
        let url = directory.appendingPathComponent(name)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return url
    }

    func cacheSizeBytes() -> Int64 {
        guard let urls = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        return urls.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    func clear() throws {
        try? fileManager.removeItem(at: directory)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func trim() throws {
        let limit: Int64 = 64 * 1024 * 1024 * 85 / 100
        guard cacheSizeBytes() > limit else { return }
        let urls = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])
        let sorted = urls.sorted {
            (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                < (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        var size = cacheSizeBytes()
        for url in sorted where size > limit {
            let bytes = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            try? fileManager.removeItem(at: url)
            size -= bytes
        }
    }

    private func mime(of data: Data) -> String? {
        let bytes = [UInt8](data.prefix(16))
        if bytes.starts(with: [0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        if bytes.starts(with: Array("GIF8".utf8)) { return "image/gif" }
        if bytes.starts(with: Array("RIFF".utf8)), bytes.count >= 12,
           Array(bytes[8..<12]) == Array("WEBP".utf8) { return "image/webp" }
        return nil
    }

    private func mime(for url: URL) -> String {
        (try? Data(contentsOf: url)).flatMap(mime(of:)) ?? "image/jpeg"
    }
}
