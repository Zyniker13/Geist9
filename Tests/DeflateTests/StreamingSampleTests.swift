import XCTest
import Deflate

/// One-shot generator for the committed flushed-streaming sample that
/// `scripts/gen-fixtures.py --verify` decodes with Python's `zlib`.
///
/// Run manually to (re)generate `Tests/Fixtures/streaming-sample/`:
///   GENERATE_STREAMING_SAMPLE=1 swift test --filter StreamingSampleTests
/// The committed bytes are the source of truth; this test only writes them.
final class StreamingSampleTests: XCTestCase {
    // (name, input, wrapper, level, chunk sizes)
    // Chunk sizes are deliberately uneven so the flush points are not
    // aligned to any regular boundary.
    private static let samples: [(String, [UInt8], Wrapper, Int, [Int])] = {
        let text = Array(String(repeating: "Hello, swift-deflate. ", count: 200).utf8)
        let chunks = [100, 50, 300, 73, 200, 1, 400, 37, 500, 13]
        return [
            ("text__raw__flushed", text, .raw, 6, chunks),
            ("text__zlib__flushed", text, .zlib, 6, chunks),
            ("text__gzip__flushed", text, .gzip, 6, chunks),
        ]
    }()

    func testGenerateStreamingSample() throws {
        guard ProcessInfo.processInfo.environment["GENERATE_STREAMING_SAMPLE"] != nil
        else {
            print("skip: set GENERATE_STREAMING_SAMPLE=1 to regenerate the sample")
            return
        }
        let dir = try sampleDir()
        for (name, input, wrapper, level, chunks) in Self.samples {
            let stream = StreamingDeflate(level: level, wrapper: wrapper)
            var pos = 0
            for size in chunks {
                let end = min(pos + size, input.count)
                if pos < input.count {
                    try stream.feed(Array(input[pos..<end]))
                    pos = end
                }
                try stream.flush()
            }
            // Feed any remaining bytes and finish.
            if pos < input.count {
                try stream.feed(Array(input[pos...]))
            }
            try stream.finish()
            let out = stream.drain()
            let url = dir.appendingPathComponent(name + ".bin")
            try Data(out).write(to: url)
            let inURL = dir.appendingPathComponent(name + ".input.bin")
            try Data(input).write(to: inURL)
            print("wrote \(name).bin (\(out.count) bytes) from \(input.count)-byte input")
        }
    }

    private func sampleDir() throws -> URL {
        let fileURL = URL(fileURLWithPath: #file)
        let root = fileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let dir = root
            .appendingPathComponent("Tests")
            .appendingPathComponent("Fixtures")
            .appendingPathComponent("streaming-sample")
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
