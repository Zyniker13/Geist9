import XCTest
import Deflate

/// M2: malformed streams must be rejected with a specific error
/// (ROADMAP.md, milestone 2, "Done when").
///
/// Each case in `Tests/Fixtures/bad-streams.json` is a hand-crafted byte
/// sequence that violates one rule of RFC 1951, 1950, or 1952. The test
/// decodes it and checks that the thrown error message contains the
/// expected substring.
final class BadStreamTests: XCTestCase {

    private static let fixturesDir: URL = {
        #if SWIFT_PACKAGE
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
        #else
        fatalError("XCTest bundle path not available")
        #endif
    }()

    private static func loadCases() throws -> [[String: Any]] {
        let url = fixturesDir.appendingPathComponent("bad-streams.json")
        let data = try Data(contentsOf: url)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw DeflateError.malformed("bad-streams.json: expected an array of objects")
        }
        return obj
    }

    func testBadStreams() throws {
        let cases = try Self.loadCases()
        XCTAssertFalse(cases.isEmpty, "bad-streams.json is empty")
        for entry in cases {
            let name = entry["name"] as? String ?? "unknown"
            let wrapperStr = entry["wrapper"] as? String ?? "raw"
            let hex = entry["data"] as? String ?? ""
            let expectedError = entry["error"] as? String ?? ""
            let wrapper = Wrapper(rawValue: wrapperStr) ?? .raw

            var bytes: [UInt8] = []
            var i = 0
            while i + 1 < hex.count {
                let range = hex.index(hex.startIndex, offsetBy: i)..<hex.index(hex.startIndex, offsetBy: i + 2)
                guard let byte = UInt8(String(hex[range]), radix: 16) else {
                    XCTFail("\(name): bad hex byte '\(hex[range])'")
                    return
                }
                bytes.append(byte)
                i += 2
            }

            do {
                let result = try Deflate.inflate(bytes, wrapper: wrapper)
                XCTFail("\(name): expected an error but got \(result.count) bytes")
            } catch let error as DeflateError {
                let msg: String
                switch error {
                case .malformed(let m): msg = m
                case .notImplemented: msg = "notImplemented"
                case .limitExceeded(let l): msg = "limitExceeded: \(l)"
                }
                XCTAssertTrue(
                    msg.contains(expectedError),
                    "\(name): expected error containing '\(expectedError)', got '\(msg)'"
                )
            }
        }
    }
}
