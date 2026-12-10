import Deflate
import Foundation
import XCTest

/// The M0 fixture harness.
///
/// Loads every committed fixture, tries to decode it, and reports the pass
/// count per wrapper and level. It reads `expected-failures.txt` and fails if
/// a listed fixture starts passing (the list only ever shrinks) or if a
/// fixture not on the list fails.
final class FixtureHarnessTests: XCTestCase {

    private var fixturesDir: URL!
    private var manifest: [String: Any]!
    private var expectedFailures: Set<String> = []

    override func setUp() {
        super.setUp()
        guard let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil) else {
            XCTFail("Fixtures resource not found in the test bundle")
            return
        }
        fixturesDir = url
        let manifestPath = fixturesDir.appendingPathComponent("manifest.json")
        guard let data = try? Data(contentsOf: manifestPath),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            XCTFail("could not read manifest.json")
            return
        }
        manifest = obj
        let efPath = fixturesDir.appendingPathComponent("expected-failures.txt")
        if let text = try? String(contentsOf: efPath, encoding: .utf8) {
            for line in text.split(separator: "\n") {
                let s = line.trimmingCharacters(in: .whitespaces)
                if s.isEmpty || s.hasPrefix("#") { continue }
                // The first token is the fixture name; the rest is the reason.
                if let key = s.split(separator: " ").first {
                    expectedFailures.insert(String(key))
                }
            }
        }
    }

    func testFixtureHarness() throws {
        guard fixturesDir != nil, manifest != nil else { return }
        let compressed = manifest["compressed"] as? [String: [String: Any]] ?? [:]
        let inputs = manifest["inputs"] as? [String: [String: Any]] ?? [:]

        var pass = 0
        var fail = 0
        var unexpectedPass: [String] = []
        var unexpectedFail: [String] = []
        var perWrapper: [String: (pass: Int, total: Int)] = [:]

        for (key, meta) in compressed.sorted(by: { $0.key < $1.key }) {
            let wrapper = meta["wrapper"] as? String ?? "?"
            let inputName = meta["input"] as? String ?? "?"
            let binPath = fixturesDir.appendingPathComponent("compressed/\(key).bin")
            let inPath = fixturesDir.appendingPathComponent("inputs/\(inputName).bin")
            guard let comp = try? Data(contentsOf: binPath),
                  let input = try? Data(contentsOf: inPath) else {
                unexpectedFail.append(key)
                fail += 1
                continue
            }
            let w = Wrapper(rawValue: wrapper) ?? .raw
            let decoded: [UInt8]?
            do {
                decoded = try Deflate.inflate([UInt8](comp), wrapper: w)
            } catch {
                decoded = nil
            }
            let ok = decoded != nil && Array(decoded!) == Array(input)

            perWrapper[wrapper, default: (0, 0)].total += 1
            if ok {
                pass += 1
                perWrapper[wrapper, default: (0, 0)].pass += 1
                if expectedFailures.contains(key) {
                    unexpectedPass.append(key)
                }
            } else {
                fail += 1
                if !expectedFailures.contains(key) {
                    unexpectedFail.append(key)
                }
            }
        }

        // Report the pass count per wrapper and level.
        print("fixture harness: \(pass) pass, \(fail) fail of \(compressed.count)")
        for (w, c) in perWrapper.sorted(by: { $0.key < $1.key }) {
            print("  \(w): \(c.pass)/\(c.total)")
        }

        if !unexpectedPass.isEmpty {
            XCTFail("\(unexpectedPass.count) listed fixture(s) started passing: " +
                unexpectedPass.prefix(5).map { $0 }.joined(separator: ", "))
        }
        if !unexpectedFail.isEmpty {
            XCTFail("\(unexpectedFail.count) unlisted fixture(s) failed: " +
                unexpectedFail.prefix(5).map { $0 }.joined(separator: ", "))
        }
        _ = inputs
    }
}
