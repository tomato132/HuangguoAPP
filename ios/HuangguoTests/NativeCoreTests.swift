import XCTest
@testable import HuangguoCore

final class NativeCoreTests: XCTestCase {
    func testOriginValidation() throws {
        XCTAssertEqual(try SiteProfile.validatedOrigin("example.com"), "https://example.com")
        XCTAssertEqual(try SiteProfile.validatedOrigin("https://example.com:443/"), "https://example.com")
        XCTAssertThrowsError(try SiteProfile.validatedOrigin("http://example.com"))
        XCTAssertThrowsError(try SiteProfile.validatedOrigin("https://example.com/private"))
        XCTAssertThrowsError(try SiteProfile.validatedOrigin("https://user@example.com"))
    }

    func testRouteReplacement() throws {
        let profile = SiteProfile(root: [
            "origin": "https://example.com/",
            "routes": ["detail": "/video/{id}/", "episode": "/video/{id}/ep-{episode}/"]
        ])
        XCTAssertEqual(try profile.route("detail", replacements: ["id": "42"]), "/video/42/")
        XCTAssertEqual(try profile.route("episode", replacements: ["id": "42", "episode": "3"]),
                       "/video/42/ep-3/")
        XCTAssertThrowsError(try profile.route("detail"))
    }

    func testJSONRejectsInvalidArguments() {
        XCTAssertThrowsError(try JSONSupport.object(from: "not-json"))
        XCTAssertThrowsError(try JSONSupport.object(from: "[1,2,3]"))
    }

    func testBookmarkAndProgressPersist() {
        withStore { store in
            XCTAssertTrue(try store.toggleBookmark(["id": "42", "title": "测试剧", "cover": "cover.jpg"]))
            XCTAssertTrue(store.hasBookmark("42"))
            try store.recordProgress([
                "id": "42", "episode": 1, "title": "测试剧", "cover": "cover.jpg",
                "position": 10000, "duration": 20000, "completed": false
            ])
            let library = try store.library()
            XCTAssertEqual(JSONSupport.array(library["bookmarks"]).count, 1)
            XCTAssertEqual(JSONSupport.array(library["progress"]).count, 1)
            XCTAssertFalse(try store.toggleBookmark(["id": "42"]))
            XCTAssertFalse(store.hasBookmark("42"))
        }
    }

    func testContentCacheRoundTrip() {
        withStore { store in
            try store.saveCache(key: "home", data: ["items": [["id": "42"]]])
            let cached = try store.execute(action: "cached", args: ["key": "home"]) as? JSONObject
            XCTAssertEqual(JSONSupport.array(cached?["items"]).count, 1)
            XCTAssertGreaterThan(store.cacheSizeBytes(), 0)
            _ = try store.execute(action: "clear-content-cache", args: [:])
            XCTAssertEqual(store.cacheSizeBytes(), 0)
        }
    }

    private func withStore(_ body: (AppStore) throws -> Void) {
        let suite = "NativeCoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        do {
            let store = try AppStore(defaults: defaults, cacheDirectory: directory)
            try body(store)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
