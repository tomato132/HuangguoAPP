import XCTest
@testable import HuangguoCore

final class AgeConfirmationStoreTests: XCTestCase {
    func testConfirmationPersistsPerDefaultsSuite() {
        let suite = "AgeConfirmationStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AgeConfirmationStore(defaults: defaults, key: "test-confirmed")
        XCTAssertFalse(store.isConfirmed)
        store.confirm()
        XCTAssertTrue(store.isConfirmed)
        XCTAssertTrue(AgeConfirmationStore(defaults: defaults, key: "test-confirmed").isConfirmed)
    }

    func testDifferentKeyDoesNotLeakConfirmation() {
        let suite = "AgeConfirmationStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        AgeConfirmationStore(defaults: defaults, key: "one").confirm()
        XCTAssertFalse(AgeConfirmationStore(defaults: defaults, key: "two").isConfirmed)
    }
}
