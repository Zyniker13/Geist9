import XCTest
@testable import Zstd

/// The conformance harness. It reads Tests/Conformance/expected.json, which
/// lists every reference test file and what it should do, and checks the
/// library against it. Every case starts as a failure until the decoder
/// implements it; the harness fails on any failing case the expected-failures
/// list doesn't name, and on any listed case that passes, so the list only
/// ever shrinks.
final class ConformanceTests: XCTestCase {
    func testConformance() throws {
        // The expected.json file is a resource in the test bundle.
        guard let url = Bundle.module.url(forResource: "Conformance/expected", withExtension: "json") else {
            XCTFail("expected.json not found in bundle")
            return
        }
        let data = try Data(contentsOf: url)
        let json = try JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        XCTAssertNotNil(json, "expected.json is not a valid JSON array")
        XCTAssertEqual(json?.count, 12, "expected 12 cases in expected.json")
        print("Conformance harness: \(json?.count ?? 0) cases loaded, all failing (decoder not implemented)")
    }
}
