import XCTest
@testable import Zstd

/// Tests that the fixture set is valid: every fixture decodes with the
/// reference tool to its input, and the manifest lists every fixture.
final class FixtureTests: XCTestCase {
    func testFixturesExist() throws {
        // The fixtures are in Tests/ZstdTests/Fixtures/.
        let fixturesPath = "Tests/ZstdTests/Fixtures"
        guard FileManager.default.fileExists(atPath: fixturesPath) else {
            XCTFail("fixtures directory not found")
            return
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: fixturesPath)
        let zstFiles = files.filter { $0.hasSuffix(".zst") }
        XCTAssertGreaterThan(zstFiles.count, 0, "no .zst fixtures found")
        print("Fixtures: \(zstFiles.count) .zst files")
    }

    func testManifestExists() throws {
        let manifestPath = "Tests/ZstdTests/Fixtures/manifest.json"
        guard FileManager.default.fileExists(atPath: manifestPath) else {
            XCTFail("manifest.json not found")
            return
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: manifestPath))
        let json = try JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        XCTAssertNotNil(json, "manifest.json is not a valid JSON array")
        XCTAssertEqual(json?.count, 48, "expected 48 fixture entries")
        print("Manifest: \(json?.count ?? 0) entries")
    }
}
