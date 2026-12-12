import XCTest
import Deflate

/// Verifies the examples in README.md against the real API, so the guide
/// cannot drift from the code.
final class READMEExampleTests: XCTestCase {

    // README "Compress and decompress".
    func testCompressAndDecompress() throws {
        let input = Array("Hello, swift-deflate. ".utf8)
        let compressed = try Deflate.deflate(input, level: 6, wrapper: .zlib)
        let restored = try Deflate.inflate(compressed, wrapper: .zlib)
        XCTAssertEqual(restored, input)
    }

    // README "Choose the wrapper": all three wrappers round-trip.
    func testAllWrappersRoundTrip() throws {
        let input = Array("The quick brown fox jumps over the lazy dog. ".utf8)
        for wrapper in Wrapper.allCases {
            let compressed = try Deflate.deflate(input, level: 6, wrapper: wrapper)
            let restored = try Deflate.inflate(compressed, wrapper: wrapper)
            XCTAssertEqual(restored, input, "round trip failed for \(wrapper)")
        }
    }

    // README "Streaming decompression": feed chunks, drain, check isComplete.
    func testStreamingDecompression() throws {
        let input = Array(String(repeating: "streaming decompression in chunks. ",
                                 count: 100).utf8)
        let compressed = try Deflate.deflate(input, level: 6, wrapper: .zlib)
        // Feed in small chunks of a fixed size.
        var out: [UInt8] = []
        let stream = Deflate.streamingInflate(wrapper: .zlib)
        var i = 0
        while i < compressed.count {
            let end = min(i + 7, compressed.count)
            try stream.feed(Array(compressed[i ..< end]))
            out += stream.drain()
            i = end
        }
        XCTAssertTrue(stream.isComplete)
        XCTAssertEqual(out, input)
    }

    // README "Streaming compression": feed chunks, drain, finish.
    func testStreamingCompression() throws {
        let input = Array(String(repeating: "streaming compression in chunks. ",
                                 count: 100).utf8)
        // Split the input into small chunks, as the README example does.
        var chunks: [[UInt8]] = []
        var i = 0
        while i < input.count {
            let end = min(i + 7, input.count)
            chunks.append(Array(input[i ..< end]))
            i = end
        }
        var out: [UInt8] = []
        let stream = Deflate.streamingDeflate(level: 6, wrapper: .zlib)
        for chunk in chunks {
            try stream.feed(chunk)
            out += stream.drain()
        }
        try stream.finish()
        out += stream.drain()
        XCTAssertTrue(stream.isComplete)
        // The streamed bytes must be a valid zlib stream that decodes to the
        // input, and must match the one-shot encoder exactly (no flush).
        XCTAssertEqual(out, try Deflate.deflate(input, level: 6, wrapper: .zlib))
        XCTAssertEqual(try Deflate.inflate(out, wrapper: .zlib), input)
    }

    // README "Limits against decompression bombs": maxOutput is enforced.
    func testMaxOutputLimit() throws {
        let input = Array(String(repeating: "a", count: 10_000).utf8)
        let compressed = try Deflate.deflate(input, level: 6, wrapper: .zlib)
        let stream = Deflate.streamingInflate(wrapper: .zlib, maxOutput: 100)
        var threw = false
        do {
            var i = 0
            while i < compressed.count {
                let end = min(i + 7, compressed.count)
                try stream.feed(Array(compressed[i ..< end]))
                _ = stream.drain()
                i = end
            }
        } catch {
            threw = true
        }
        XCTAssertTrue(threw, "maxOutput limit should have thrown")
    }
}
