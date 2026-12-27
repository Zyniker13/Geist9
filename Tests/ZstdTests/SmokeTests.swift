import XCTest
@testable import Zstd

/// A smoke test that the package builds and the library is importable.
final class SmokeTests: XCTestCase {
    func testSmoke() {
        XCTAssertEqual(1 + 1, 2)
    }
}
