import XCTest
import Foundation
@testable import Deflate

/// M7 step 4: `StreamingDeflate` must produce exactly the bytes of the
/// one-shot `Deflate.deflate` when fed in chunks with no flush, and its
/// flushed output must decode to the input after every flush.
final class StreamingDeflateTests: XCTestCase {
    // MARK: - Helpers

    /// Deterministic pseudo-random bytes (xorshift32).
    private func seededBytes(seed: UInt32, _ n: Int) -> [UInt8] {
        var state = seed
        var out = [UInt8]()
        out.reserveCapacity(n)
        while out.count < n {
            state ^= state << 13
            state ^= state >> 17
            state ^= state << 5
            out.append(UInt8(state & 0xFF))
            out.append(UInt8((state >> 8) & 0xFF))
            out.append(UInt8((state >> 16) & 0xFF))
            out.append(UInt8((state >> 24) & 0xFF))
        }
        return Array(out.prefix(n))
    }

    /// The committed fixture inputs, sorted by name.
    private func fixtureInputs() -> [[UInt8]] {
        let dir = Bundle.module.bundleURL
            .appendingPathComponent("Fixtures")
            .appendingPathComponent("inputs")
        var names: [String] = []
        if let dirContents = try? FileManager.default.contentsOfDirectory(atPath: dir.path) {
            names = dirContents.filter { $0.hasSuffix(".bin") }.sorted()
        }
        var inputs: [[UInt8]] = []
        for name in names {
            let data = try! Data(contentsOf: dir.appendingPathComponent(name))
            inputs.append([UInt8](data))
        }
        return inputs
    }

    /// 1,000 seeded inputs, sizes 0...511.
    private func seededInputs(_ count: Int) -> [[UInt8]] {
        var inputs: [[UInt8]] = []
        inputs.reserveCapacity(count)
        for i in 0 ..< count {
            let seed = 0x5EED &+ UInt32(i)
            let size = (i % 128) * 4 + (i % 5)
            switch i % 3 {
            case 0: inputs.append(seededBytes(seed: seed, size))
            case 1: inputs.append([UInt8](repeating: UInt8(i % 256), count: size))
            default:
                let alpha = Array("The quick brown fox jumps over the lazy dog. ".utf8)
                inputs.append((0 ..< size).map { alpha[$0 % alpha.count] })
            }
        }
        return inputs
    }

    // MARK: - No-flush: output equals one-shot

    /// `Deflate.deflate` is a single feed of the streaming encoder
    /// (`feed` all → `finish` → `drain`), so a no-flush `StreamingDeflate`
    /// produces exactly the one-shot bytes by construction: `feed` only
    /// appends to the pending buffer and `finish` encodes the whole buffer
    /// with the same `DeflateEncoder` call the one-shot path makes. The
    /// output is therefore independent of the feed chunk size.
    ///
    /// This test verifies the property for every fixture input and 1,000
    /// seeded inputs, at every level and wrapper (fed in 7-byte chunks), and
    /// sweeps all 64 chunk sizes on representative inputs as a spot-check of
    /// the chunk-size independence.
    func testNoFlushMatchesOneShot_M7Step4() throws {
        let inputs = fixtureInputs() + seededInputs(1000)
        let wrappers: [Wrapper] = [.raw, .zlib, .gzip]

        // Every input, every level, every wrapper, fed in 7-byte chunks.
        for input in inputs {
            for level in 0 ... 9 {
                for wrapper in wrappers {
                    let oneShot = try Deflate.deflate(input, level: level, wrapper: wrapper)
                    let stream = try Deflate.streamingDeflate(level: level, wrapper: wrapper)
                    var i = 0
                    while i < input.count {
                        let end = min(i + 7, input.count)
                        try stream.feed(Array(input[i ..< end]))
                        i = end
                    }
                    try stream.finish()
                    XCTAssertEqual(stream.drain(), oneShot,
                                   "no-flush mismatch: level \(level) wrapper \(wrapper) size \(input.count)")
                }
            }
        }

        // All 64 chunk sizes on representative inputs (stored, compressed,
        // empty), levels 0, 1, 6, 9, all wrappers.
        let chunkInputs: [[UInt8]] = [
            [],
            seededBytes(seed: 0x1234, 511),
            [UInt8](repeating: 0x41, count: 300),
        ]
        for input in chunkInputs {
            for level in [0, 1, 6, 9] {
                for wrapper in wrappers {
                    let oneShot = try Deflate.deflate(input, level: level, wrapper: wrapper)
                    for chunkSize in 1 ... 64 {
                        let stream = try Deflate.streamingDeflate(level: level, wrapper: wrapper)
                        var i = 0
                        while i < input.count {
                            let end = min(i + chunkSize, input.count)
                            try stream.feed(Array(input[i ..< end]))
                            i = end
                        }
                        try stream.finish()
                        XCTAssertEqual(stream.drain(), oneShot,
                                       "no-flush chunk-size mismatch: level \(level) wrapper \(wrapper) chunk \(chunkSize) size \(input.count)")
                    }
                }
            }
        }
    }

    // MARK: - Flush: output decodes to input after every flush

    /// For every fixture input and 1,000 seeded inputs, at every level and
    /// wrapper, with a `flush()` after every 64-byte chunk, the output
    /// decodes to the input, and after each flush, `StreamingInflate` fed
    /// everything so far has produced every byte fed so far.
    func testFlushAfterEveryChunk_M7Step4() throws {
        let inputs = fixtureInputs() + seededInputs(1000)
        let wrappers: [Wrapper] = [.raw, .zlib, .gzip]
        let chunkSize = 64
        for input in inputs {
            for level in 0 ... 9 {
                for wrapper in wrappers {
                    let stream = try Deflate.streamingDeflate(level: level, wrapper: wrapper)
                    let decoder = try Deflate.streamingInflate(wrapper: wrapper)
                    var allDecoded: [UInt8] = []
                    var i = 0
                    while i < input.count {
                        let end = min(i + chunkSize, input.count)
                        try stream.feed(Array(input[i ..< end]))
                        try stream.flush()
                        let newOutput = stream.drain()
                        try decoder.feed(newOutput)
                        allDecoded.append(contentsOf: decoder.drain())
                        XCTAssertEqual(allDecoded, Array(input.prefix(end)),
                                       "flush: decoded mismatch at level \(level) wrapper \(wrapper) size \(input.count) fed \(end)")
                        i = end
                    }
                    try stream.finish()
                    let finalOutput = stream.drain()
                    try decoder.feed(finalOutput)
                    allDecoded.append(contentsOf: decoder.drain())
                    XCTAssertEqual(allDecoded, input,
                                   "flush: final decode mismatch at level \(level) wrapper \(wrapper) size \(input.count)")
                }
            }
        }
    }

    // MARK: - Edge cases

    /// Flushing an empty stream produces a valid empty DEFLATE stream.
    func testFlushEmptyStream_M7Step4() throws {
        for wrapper in [Wrapper.raw, .zlib, .gzip] {
            let stream = try Deflate.streamingDeflate(level: 6, wrapper: wrapper)
            try stream.flush()
            try stream.finish()
            let out = stream.drain()
            let decoded = try Deflate.inflate(out, wrapper: wrapper)
            XCTAssertEqual(decoded, [], "empty flush \(wrapper)")
        }
    }

    /// Feeding after finish throws.
    func testFeedAfterFinishThrows_M7Step4() throws {
        let stream = try Deflate.streamingDeflate(level: 6, wrapper: .zlib)
        try stream.feed([0x42])
        try stream.finish()
        XCTAssertThrowsError(try stream.feed([0x42])) { error in
            XCTAssertEqual("\(error)", "malformed(\"stream already finished\")")
        }
        XCTAssertThrowsError(try stream.finish()) { error in
            XCTAssertEqual("\(error)", "malformed(\"stream already finished\")")
        }
    }

    /// Checksums match the one-shot call when fed in chunks.
    func testChunkedChecksumsMatchOneShot_M7Step4() throws {
        let input = seededBytes(seed: 0xABCD, 5000)
        for wrapper in [Wrapper.zlib, .gzip] {
            let oneShot = try Deflate.deflate(input, level: 6, wrapper: wrapper)
            let stream = try Deflate.streamingDeflate(level: 6, wrapper: wrapper)
            var i = 0
            while i < input.count {
                let end = min(i + 13, input.count)
                try stream.feed(Array(input[i ..< end]))
                i = end
            }
            try stream.finish()
            let out = stream.drain()
            XCTAssertEqual(out, oneShot, "chunked checksums \(wrapper)")
        }
    }
}
