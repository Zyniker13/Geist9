import XCTest
import Deflate

/// One-shot generator for the committed encoder-output sample that
/// `scripts/gen-fixtures.py --verify` decodes with Python's `zlib`.
///
/// Run manually to (re)generate `Tests/Fixtures/encoder-sample/`:
///   swift test --filter EncoderSampleTests
/// The committed bytes are the source of truth; this test only writes them.
final class EncoderSampleTests: XCTestCase {
    // (name, input, wrapper, level)
    private static let samples: [(String, [UInt8], Wrapper, Int)] = {
        let text = Array(String(repeating: "Hello, swift-deflate. ", count: 200).utf8)
        let random100k = seededBytes(seed: 0x5EED &+ 1, 100000)
        return [
            ("text__zlib__6", text, .zlib, 6),
            ("text__gzip__0", text, .gzip, 0),
            ("random-100k__raw__6", random100k, .raw, 6),
        ]
    }()

    func testGenerateEncoderSample() throws {
        // No-op in normal runs (including CI). Set GENERATE_ENCODER_SAMPLE=1
        // to (re)write the committed sample; the committed bytes are the
        // source of truth that --verify decodes.
        guard ProcessInfo.processInfo.environment["GENERATE_ENCODER_SAMPLE"] != nil
        else {
            print("skip: set GENERATE_ENCODER_SAMPLE=1 to regenerate the sample")
            return
        }
        let dir = try sampleDir()
        for (name, input, wrapper, level) in Self.samples {
            let out = try Deflate.deflate(input, level: level, wrapper: wrapper)
            let url = dir.appendingPathComponent(name + ".bin")
            try Data(out).write(to: url)
            // Also commit the input so --verify knows what to expect.
            let inURL = dir.appendingPathComponent(name + ".input.bin")
            try Data(input).write(to: inURL)
            print("wrote \(name).bin (\(out.count) bytes) from \(input.count)-byte input")
        }
    }

    private func sampleDir() throws -> URL {
        // #file is .../Tests/DeflateTests/EncoderSampleTests.swift, so the
        // repo root is three levels up. Write into the source tree so the
        // committed sample is the artifact --verify decodes.
        let fileURL = URL(fileURLWithPath: #file)
        let root = fileURL
            .deletingLastPathComponent() // DeflateTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
        let dir = root
            .appendingPathComponent("Tests")
            .appendingPathComponent("Fixtures")
            .appendingPathComponent("encoder-sample")
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

/// Deterministic pseudo-random bytes (mirrors gen-fixtures.py seeded_bytes).
func seededBytes(seed: UInt32, _ n: Int) -> [UInt8] {
    var out = [UInt8]()
    var state = seed
    while out.count < n {
        state ^= state << 13
        state ^= state >> 17
        state ^= state << 5
        out.append(UInt8((state >> 24) & 0xFF))
        out.append(UInt8((state >> 16) & 0xFF))
        out.append(UInt8((state >> 8) & 0xFF))
        out.append(UInt8(state & 0xFF))
    }
    return Array(out.prefix(n))
}
