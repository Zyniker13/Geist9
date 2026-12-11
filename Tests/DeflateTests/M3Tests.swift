import Deflate
import Foundation
import XCTest

/// M3 tests: streaming decoder, limits, and fuzz.
final class M3Tests: XCTestCase {

    private var fixturesDir: URL!
    private var manifest: [String: Any]!

    override func setUp() {
        super.setUp()
        guard let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil) else {
            XCTFail("Fixtures resource not found")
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
    }

    /// Load all (compressed, input, wrapper) triples from the manifest.
    private func loadFixtures() -> [(key: String, comp: [UInt8], input: [UInt8], wrapper: Wrapper)] {
        guard let compressed = manifest?["compressed"] as? [String: [String: Any]] else {
            return []
        }
        var result: [(String, [UInt8], [UInt8], Wrapper)] = []
        for (key, meta) in compressed.sorted(by: { $0.key < $1.key }) {
            let wrapper = meta["wrapper"] as? String ?? "raw"
            let inputName = meta["input"] as? String ?? ""
            let binPath = fixturesDir.appendingPathComponent("compressed/\(key).bin")
            let inPath = fixturesDir.appendingPathComponent("inputs/\(inputName).bin")
            guard let comp = try? Data(contentsOf: binPath),
                  let input = try? Data(contentsOf: inPath) else { continue }
            let w = Wrapper(rawValue: wrapper) ?? .raw
            result.append((key, [UInt8](comp), [UInt8](input), w))
        }
        return result
    }

    /// Streaming decoding must equal one-shot decoding for every fixture
    /// at every chunk size from 1 to 64.
    func testStreamingMatchesOneShot_RFC1951_Section311() throws {
        let fixtures = loadFixtures()
        XCTAssertFalse(fixtures.isEmpty, "no fixtures loaded")
        var failures: [String] = []
        for fix in fixtures {
            let oneShot: [UInt8]
            do {
                oneShot = try Deflate.inflate(fix.comp, wrapper: fix.wrapper)
            } catch {
                continue // one-shot failed; skip
            }
            for chunkSize in 1...64 {
                let s = Deflate.streamingInflate(wrapper: fix.wrapper)
                var streamed: [UInt8] = []
                do {
                    var i = 0
                    while i < fix.comp.count {
                        let end = min(i + chunkSize, fix.comp.count)
                        try s.feed(Array(fix.comp[i..<end]))
                        streamed.append(contentsOf: s.drain())
                        i = end
                    }
                    // Drain any remaining output.
                    streamed.append(contentsOf: s.drain())
                } catch {
                    failures.append("\(fix.key) chunk=\(chunkSize): \(error)")
                    continue
                }
                guard s.isComplete else {
                    failures.append("\(fix.key) chunk=\(chunkSize): not complete")
                    continue
                }
                guard streamed == oneShot else {
                    failures.append("\(fix.key) chunk=\(chunkSize): output mismatch")
                    continue
                }
            }
        }
        if !failures.isEmpty {
            XCTFail("\(failures.count) streaming mismatches: " +
                failures.prefix(5).joined(separator: "; "))
        }
    }

    /// A decompression bomb (small stream, large output) must stop with the
    /// limit error when maxOutput is set.
    func testDecompressionBomb_RFC1951_Section325() throws {
        // Build a stored block: bfinal=1, btype=0, LEN=100, NLEN=~100.
        // Byte 0: bfinal=1, btype=00 → 0x01
        // LEN=100=0x0064 (LE: 64 00), NLEN=~100&0xFFFF=0xFF9B (LE: 9B FF)
        let data: [UInt8] = Array(repeating: 0x41, count: 100)
        let comp: [UInt8] = [0x01, 0x64, 0x00, 0x9B, 0xFF] + data
        // One-shot with no limit should succeed.
        let oneShot = try Deflate.inflate(comp, wrapper: .raw)
        XCTAssertEqual(oneShot.count, 100)
        // Streaming with maxOutput=50 must throw.
        let s = Deflate.streamingInflate(wrapper: .raw, maxOutput: 50)
        var threw = false
        do {
            try s.feed(comp)
        } catch {
            threw = true
        }
        XCTAssertTrue(threw, "bomb with maxOutput=50 should throw")
    }

    /// A seeded fuzz test: mutate fixture bytes and verify each mutation
    /// either decodes or throws (never crashes).
    ///
    /// The mutation count is read from the `FUZZ_COUNT` environment variable,
    /// defaulting to 5,000 (the `scripts/check.sh` budget). Set it to 100,000
    /// for the full mode.
    func testSeededFuzz_RFC1951_Section311() throws {
        let fixtures = loadFixtures()
        XCTAssertFalse(fixtures.isEmpty, "no fixtures loaded")
        let total = ProcessInfo.processInfo.environment["FUZZ_COUNT"].flatMap { Int($0) } ?? 5000
        // Ceiling so the total is reached exactly (the `done < total` guard caps it).
        let perFixture = max(1, (total + fixtures.count - 1) / max(1, fixtures.count))
        var rng = SeededRNG(seed: 42)
        var decoded = 0
        var errored = 0
        var done = 0
        for fix in fixtures {
            for _ in 0..<perFixture {
                guard done < total else { break }
                var mutated = fix.comp
                // Flip 1-4 random bytes.
                let n = Int(rng.next() % 4) + 1
                for _ in 0..<n {
                    let idx = Int(rng.next() % UInt32(mutated.count))
                    mutated[idx] ^= UInt8(truncatingIfNeeded: rng.next() % 256)
                }
                do {
                    _ = try Deflate.inflate(mutated, wrapper: fix.wrapper)
                    decoded += 1
                } catch {
                    errored += 1
                }
                done += 1
            }
            if done >= total { break }
        }
        XCTAssertEqual(done, total)
        print("fuzz: \(decoded) decoded, \(errored) errored, 0 crashes (of \(total))")
    }
}

/// A simple deterministic PRNG (xorshift32) for reproducible fuzzing.
struct SeededRNG {
    private var state: UInt32
    init(seed: UInt32) { self.state = seed }
    mutating func next() -> UInt32 {
        state ^= state << 13
        state ^= state >> 17
        state ^= state << 5
        return state
    }
}
