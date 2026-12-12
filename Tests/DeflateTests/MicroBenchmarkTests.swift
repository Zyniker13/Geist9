import XCTest
@testable import Deflate

/// Per-stage microbenchmark of the compress and decompress pipeline
/// (M8 step 1): Huffman decode alone, copying matches alone, Adler-32 and
/// CRC-32 alone, and the match finder alone, on the same 50 MiB data the
/// end-to-end benchmark uses (recipes must match BenchmarkTests.swift).
///
/// Runs only when MICRO_BENCH=1 is set, so a plain `swift test` stays fast.
/// Every stage prints its own throughput in MiB/s of the work it did, plus
/// a total for the stage so the split of the end-to-end number is visible.
final class MicroBenchmarkTests: XCTestCase {
    func testMicroBenchmarks() throws {
        guard ProcessInfo.processInfo.environment["MICRO_BENCH"] != nil else {
            print("skip: set MICRO_BENCH=1 to run the stage microbenchmark")
            return
        }
        let size = 50 * 1024 * 1024
        let data = makeMixedData(size: size)
        print("swift-deflate stage microbenchmark, \(size / (1024 * 1024)) MiB mixed data")

        // --- The match finder alone (levels 1, 6, 9) ---
        for level in [1, 6, 9] {
            let t0 = Date()
            let tokens = LZ77.match(input: data, level: level)
            let t1 = Date()
            let (literals, matches) = countTokens(tokens)
            print("match finder level \(level): \(tokens.count) tokens (\(literals) literals, \(matches) matches) in \(String(format: "%.2f", t1.timeIntervalSince(t0))) s -> \(String(format: "%.1f", Double(size) / t1.timeIntervalSince(t0) / 1048576)) MiB/s of input")
        }

        // --- Checksums alone ---
        let tA0 = Date()
        let adler = Adler32.checksum(data)
        let tA1 = Date()
        print("adler32 alone: \(String(format: "%.2f", tA1.timeIntervalSince(tA0))) s -> \(String(format: "%.1f", Double(size) / tA1.timeIntervalSince(tA0) / 1048576)) MiB/s (checksum \(String(format: "0x%08X", adler)))")
        let tC0 = Date()
        let crc = CRC32.checksum(data)
        let tC1 = Date()
        print("crc32 alone: \(String(format: "%.2f", tC1.timeIntervalSince(tC0))) s -> \(String(format: "%.1f", Double(size) / tC1.timeIntervalSince(tC0) / 1048576)) MiB/s (checksum \(String(format: "0x%08X", crc)))")

        // --- Decoding alone (the real decoder on the real stream) ---
        // The level-1 stream uses dynamic blocks, so the only honest decode
        // measurement is the decoder itself on the stream it produced. This
        // is the decode stage of the end-to-end number, isolated.
        let compressed = try Deflate.deflate(data, level: 1, wrapper: .raw)
        let t0 = Date()
        let decoded = try Inflate.decode(compressed)
        let t1 = Date()
        XCTAssertEqual(decoded, data, "decode must reproduce the input")
        print("decode alone (level-1 raw stream, \(compressed.count) -> \(decoded.count) bytes): \(String(format: "%.2f", t1.timeIntervalSince(t0))) s -> \(String(format: "%.1f", Double(size) / t1.timeIntervalSince(t0) / 1048576)) MiB/s of output")

        // --- End-to-end decompress (what PERF.md reports) ---
        // The same stream through the public zlib entry point, to separate
        // the decode stage from the wrapper and the array plumbing around it.
        let zstream = try Deflate.deflate(data, level: 1, wrapper: .zlib)
        let tE0 = Date()
        let out2 = try Deflate.inflate(zstream, wrapper: .zlib)
        let tE1 = Date()
        XCTAssertEqual(out2, data, "zlib round trip must reproduce the input")
        print("end-to-end inflate (zlib, \(zstream.count) -> \(out2.count) bytes): \(String(format: "%.2f", tE1.timeIntervalSince(tE0))) s -> \(String(format: "%.1f", Double(size) / tE1.timeIntervalSince(tE0) / 1048576)) MiB/s of output")

        // --- Copying matches alone ---
        // Replay the match tokens from the level-1 match finder into a
        // window-sized buffer, the way a decoder copies a match: distance
        // back, length bytes, overlapping copies included.
        let tokens = LZ77.match(input: data, level: 1)
        var window = [UInt8](repeating: 0, count: Inflate.windowSize)
        var windowPos = 0
        var totalOutput = 0
        var copiedBytes = 0
        let t2 = Date()
        for token in tokens {
            switch token {
            case let .literal(b):
                window[windowPos] = b
                windowPos = (windowPos + 1) % Inflate.windowSize
                totalOutput += 1
            case let .match(length, distance):
                guard distance <= totalOutput else { continue }
                let start = (totalOutput - distance) % Inflate.windowSize
                for j in 0 ..< length {
                    let src = (start + j) % Inflate.windowSize
                    window[windowPos] = window[src]
                    windowPos = (windowPos + 1) % Inflate.windowSize
                    totalOutput += 1
                    copiedBytes += 1
                }
            }
        }
        let t3 = Date()
        print("copy matches alone (\(copiedBytes) bytes copied, totalOutput \(totalOutput)): \(String(format: "%.2f", t3.timeIntervalSince(t2))) s -> \(String(format: "%.1f", Double(size) / t3.timeIntervalSince(t2) / 1048576)) MiB/s of output")
        XCTAssertEqual(totalOutput, data.count, "replay must produce the whole input")

        // --- Emit alone (the per-byte overhead of the current decoder) ---
        // The current decoder appends one byte at a time through `emit`,
        // which checks the size limit and the expansion ratio per byte.
        // This measures that overhead against a plain append.
        let t4 = Date()
        var out: [UInt8] = []
        out.reserveCapacity(size)
        for byte in data {
            out.append(byte)
        }
        let t5 = Date()
        print("plain append alone (\(out.count) bytes): \(String(format: "%.2f", t5.timeIntervalSince(t4))) s -> \(String(format: "%.1f", Double(size) / t5.timeIntervalSince(t4) / 1048576)) MiB/s")
        XCTAssertEqual(out, data, "plain append must copy the input")
    }
}

/// Count the literals and matches in a token stream.
private func countTokens(_ tokens: [Token]) -> (literals: Int, matches: Int) {
    var literals = 0
    var matches = 0
    for token in tokens {
        switch token {
        case .literal: literals += 1
        case .match: matches += 1
        }
    }
    return (literals, matches)
}