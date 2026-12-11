import XCTest
import Deflate

/// Benchmark compress and decompress throughput on generated mixed data,
/// next to the same run of Python's zlib (scripts/bench-zlib.py).
///
/// The data recipe must match scripts/bench-zlib.py exactly:
///   - `size` bytes total (50 MiB full, 1 MiB quick)
///   - first half: the 44-byte string
///     "The quick brown fox jumps over the lazy dog. " repeated
///   - second half: xorshift32 with seed 0x5EED, 4 bytes per round, big-endian
///
/// The test runs only when BENCH_QUICK=1 (1 MiB) or BENCH_FULL=1 (50 MiB)
/// is set, so a plain `swift test` stays fast. scripts/check.sh sets
/// BENCH_QUICK=1.
final class BenchmarkTests: XCTestCase {
    func testBenchmarkCompressDecompress_RFC1951_Section324() throws {
        let env = ProcessInfo.processInfo.environment
        let quick = env["BENCH_QUICK"] != nil
        let full = env["BENCH_FULL"] != nil
        guard quick || full else {
            print("skip: set BENCH_QUICK=1 (1 MiB) or BENCH_FULL=1 (50 MiB)")
            return
        }
        let size = quick ? 1024 * 1024 : 50 * 1024 * 1024
        let data = makeMixedData(size: size)
        print("swift-deflate benchmark, \(size / (1024 * 1024)) MiB mixed data")
        for level in [1, 6, 9] {
            let t0 = Date()
            let comp = try Deflate.deflate(data, level: level, wrapper: .zlib)
            let t1 = Date()
            let tc = t1.timeIntervalSince(t0)
            let t2 = Date()
            let out = try Deflate.inflate(comp, wrapper: .zlib)
            let t3 = Date()
            let td = t3.timeIntervalSince(t2)
            XCTAssertEqual(out, data, "round trip at level \(level)")
            let compMiBs = Double(size) / tc / 1048576
            let decompMiBs = Double(comp.count) / td / 1048576
            print("level \(level): compress \(String(format: "%.1f", compMiBs)) MiB/s (\(data.count) -> \(comp.count) bytes), decompress \(String(format: "%.1f", decompMiBs)) MiB/s")
        }
    }
}

/// Half repeated text, half xorshift32 (seed 0x5EED, 4 bytes/round, big-endian).
/// Must match scripts/bench-zlib.py make_data exactly.
func makeMixedData(size: Int) -> [UInt8] {
    let text = Array("The quick brown fox jumps over the lazy dog. ".utf8)
    let half = size / 2
    var data = [UInt8](repeating: 0, count: size)
    // first half: repeated text
    for i in 0 ..< half {
        data[i] = text[i % text.count]
    }
    // second half: xorshift32
    var state: UInt32 = 0x5EED
    var i = half
    while i < size {
        state ^= (state << 13)
        state ^= state >> 17
        state ^= (state << 5)
        data[i] = UInt8((state >> 24) & 0xFF)
        data[i + 1] = UInt8((state >> 16) & 0xFF)
        data[i + 2] = UInt8((state >> 8) & 0xFF)
        data[i + 3] = UInt8(state & 0xFF)
        i += 4
    }
    return data
}
