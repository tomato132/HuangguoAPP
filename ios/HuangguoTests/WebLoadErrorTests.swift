import XCTest
@testable import HuangguoCore

final class WebLoadErrorTests: XCTestCase {
    func testCancellationIsNotAnError() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
        XCTAssertNil(WebLoadError.from(error))
    }

    func testOfflineErrorUsesOfflineCopy() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        let mapped = WebLoadError.from(error)
        XCTAssertEqual(mapped?.title, "网络不可用")
        XCTAssertEqual(mapped?.message, "请检查网络连接后重试。")
    }

    func testOtherErrorKeepsUsefulDescription() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut,
                            userInfo: [NSLocalizedDescriptionKey: "请求超时"])
        XCTAssertEqual(WebLoadError.from(error)?.message, "请求超时")
    }

    func testHTTPFailureUsesStatusCode() {
        let mapped = WebLoadError.http(statusCode: 503)
        XCTAssertEqual(mapped.title, "站点暂时不可用")
        XCTAssertEqual(mapped.message, "服务器返回 503，请稍后重试。")
    }
}
