import XCTest
@testable import HuangguoCore

final class AppConfigurationTests: XCTestCase {
    func testDefaultHomeIsHTTPS() throws {
        XCTAssertEqual(AppConfiguration.homeURL.absoluteString,
                       "https://d2f1636icqru0f.cloudfront.net/")
        XCTAssertEqual(AppConfiguration.homeURL.scheme, "https")
    }

    func testValidatedHomeAcceptsHTTPS() throws {
        let url = try AppConfiguration.validatedHomeURL(from: "https://Example.com/path")
        XCTAssertEqual(url.absoluteString, "https://Example.com/path")
    }

    func testValidatedHomeRejectsInvalidValues() {
        for value in ["", "http://example.com", "javascript:alert(1)", "https://", "not a url"] {
            XCTAssertThrowsError(try AppConfiguration.validatedHomeURL(from: value), value)
        }
    }
}
