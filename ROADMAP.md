# Roadmap

Goal: `swift-deflate` 0.1.0, a dependency-free Swift library (5.10+, macOS 13+, iOS 16+, Linux) that decompresses and compresses DEFLATE data exactly as RFC 1951 defines it, with the zlib (RFC 1950) and gzip (RFC 1952) wrappers, giving identical output on every platform.

Fixed choices: Swift Package Manager only; one library product, `Deflate`; no dependencies outside the Swift standard library and Foundation, and no use of Apple's Compression framework, `libz` through a system module, or any C code (they are missing or differ on Linux); MIT license; `scripts/check.sh` runs exactly what CI runs (`ubuntu-latest` and `macos-latest`, free on public repositories). APIs take and return `[UInt8]` and `Data`. A streaming decoder and encoder take input in chunks of any size and give the same bytes as the one-shot calls. Safe by default: decompression stops with an error past a configurable output size and output-to-input ratio, and malformed input is an error, never a crash or a hang. Compression levels 0 (stored) to 9 trade speed for size; the encoder's output need not match zlib's byte for byte, but it must decode to the input with any conforming decoder.

Oracles:
- zlib itself, through Python's `zlib` and `gzip` modules: `scripts/gen-fixtures.py` writes `Tests/Fixtures/` from a fixed seed, with inputs of many kinds (empty, one byte, text, runs, random bytes, sizes that cross the 32 KB window and the 65,535-byte stored-block limit) compressed at every level and with each `wbits` setting (raw, zlib, and gzip), plus a manifest of SHA-256 digests. The fixtures and the script are committed; `scripts/check.sh` doesn't need Python.
- RFC 1951, 1950, and 1952 themselves: each rule (block types, the fixed and dynamic Huffman codes, length and distance codes, the code-length alphabet, Adler-32, CRC-32, the gzip header flags) written into tests with the section number in each test name.
- Malformed streams: a hand-written list in `Tests/Fixtures/bad-streams.json`, one entry per error (a reserved block type, a stored block whose length and its complement disagree, an over-subscribed or incomplete Huffman code, a distance past the start of the output, a code 286 or 287 or distance code 30 or 31, truncation inside each part of the stream, a bad checksum, or a wrong gzip magic number or compression method), each with the error it must give.
- Round trips: for seeded random inputs, decompress(compress(x)) = x at every level, and the streaming paths equal the one-shot paths for every chunk size from 1 to 64.

## M0: Skeleton, fixtures, and CI
Package `Deflate`, `scripts/check.sh` (swift build, swift test), `.github/workflows/ci.yml` on `ubuntu-latest` and `macos-latest`, `scripts/gen-fixtures.py` and the fixtures it writes, and `Tests/Fixtures/SOURCE.md` naming the zlib version used. A test harness that loads every fixture and prints the pass count per wrapper and level. Fixtures expected to fail for now are listed in `Tests/Fixtures/expected-failures.txt`, one fixture name and reason per line, never skipped silently; the harness fails if a listed fixture starts passing, so the list only ever shrinks.
Done when: `scripts/check.sh` passes locally and on CI, and `STATUS.md` records the starting pass counts.

## M1: Bits, Huffman codes, and checksums
A bit reader that takes bits least-significant first as RFC 1951 section 3.1.1 says, canonical Huffman code construction from code lengths (section 3.2.2) that rejects over-subscribed and incomplete codes (except the one-code distance case the RFC allows), Adler-32 and CRC-32.
Done when: unit tests cover each rule, including the RFC's own example code in section 3.2.2, and Adler-32 and CRC-32 match zlib's values for the fixture inputs.

## M2: Inflate
Raw DEFLATE decoding: stored, fixed-Huffman, and dynamic-Huffman blocks, length and distance codes with their extra bits, and copies that overlap their own output. Then the zlib and gzip wrappers, including the gzip header's optional fields and multi-member gzip files.
Done when: every fixture decodes to its input, every entry in `bad-streams.json` gives its error, and `expected-failures.txt` holds no decoding entries.

## M3: Streaming inflate and limits
A streaming decoder that takes input in chunks of any size, keeps only the 32 KB window it needs, and reports how many input bytes it used, plus the output-size and ratio limits.
Done when: streaming decoding equals one-shot decoding for every fixture at every chunk size from 1 to 64, a test shows a decompression bomb (a small stream that expands past the limit) stopping with the limit error, and a seeded fuzz test (100,000 mutated fixtures in the full mode, 5,000 in `scripts/check.sh`) shows every input decoding or failing with an error, never a crash or a hang.

## M4: Deflate
Compression at levels 0 to 9: stored blocks, LZ77 matching with hash chains over the 32 KB window, and a choice per block between fixed and dynamic Huffman codes with length-limited (15-bit) code lengths. Then the zlib and gzip wrappers and a streaming encoder with flush.
Done when: decompress(compress(x)) = x at every level for 10,000 seeded inputs and every fixture input, Python's `zlib` decodes a committed sample of the encoder's output (checked by `scripts/gen-fixtures.py --verify`), and the compressed size at level 6 is within 5% of zlib's on the text fixtures.

## M5: Performance
A benchmark (compress and decompress 50 MB of generated mixed data at levels 1, 6, and 9; record the throughput in `docs/PERF.md` next to the same run of Python's `zlib`) with a quick mode in `scripts/check.sh`.
Done when: the benchmark runs in `scripts/check.sh` and `docs/PERF.md` records the numbers.

## M6: Documentation and 0.1.0
README API guide with examples verified against the real API by a test, `CHANGELOG.md`, and tag `v0.1.0`.
Done when: the tag is pushed on a commit whose CI is green on both platforms. Then list "Move to BITS-Freeware" under Needs the Maintainer.

## M7: Close the gaps, 0.2.0
A review of 0.1.0 against this roadmap found these gaps. Close each one, in this order, one pull-request-sized step at a time.

1. **Honest benchmark numbers.** `BenchmarkTests` divides by the compressed size when it reports decompression, while `scripts/bench-zlib.py` divides by the uncompressed size, so the two columns in `docs/PERF.md` don't measure the same thing. Report both sides as uncompressed bytes per second. Add a third part to the benchmark data in both scripts, built the same way from the same seed: words drawn from a fixed vocabulary of a few hundred English words, so repeats are long, overlapping, and at many distances. Re-run both scripts and replace the tables. This is the baseline the later steps are measured against.
2. **Table-driven decoding.** `HuffmanCode.decode` reads one bit at a time and looks each partial code up in a dictionary, which is why decompression runs at about 15 MiB/s against zlib's 2,000 to 3,400. Replace it with a lookup table: a primary table indexed by the next 9 or 10 bits (symbol and code length in one entry), plus second-level tables for longer codes, and a `BitReader` that refills a 64-bit buffer a whole word at a time and peeks without consuming. Use the same tables in `Inflate` and `InflateStream`. Write output into one growing buffer, not byte-by-byte appends through a 32 KB copy. Every existing test, fixture, bad stream, and the fuzz must still pass unchanged.
3. **Levels that mean something.** On the benchmark data every level gives the same bytes, and the encoder has no lazy matching. Follow zlib's design: levels 1 to 3 take the first match that is good enough and insert fewer positions, and levels 4 to 9 use lazy matching (look one position ahead and emit a literal if the next match is longer), with the chain length, the lazy limit, and the nice length growing by level. Record the per-level parameters in a table in `docs/PERF.md`.
4. **A streaming encoder with flush.** The roadmap's fixed choices and M4 call for one, and 0.1.0 has none. Add `StreamingDeflate` (level and wrapper set at creation; `feed(_:)`, `flush()`, `finish()`, and `drain()`, with `Data` overloads like the decoder's). `flush()` ends the current block and writes an empty stored block (the bytes `00 00 FF FF`), so everything fed so far can be decoded at once. Make the one-shot `Deflate.deflate` a single feed of the streaming encoder, so the two can't drift.
5. **Tag 0.2.0.** `CHANGELOG.md` gets a 0.2.0 entry, the README gets the streaming encoder in its API guide (verified by `READMEExampleTests`), and `v0.2.0` is tagged on a commit whose CI is green on both platforms.

Done when:
- `docs/PERF.md` shows release-mode decompression of the 50 MiB data at no less than one fifteenth of zlib's throughput on the same machine, and compression at level 1 at no less than one third of zlib's level 1, both measured in uncompressed bytes per second.
- A test reads the zlib-made fixtures for the text inputs and checks that our compressed size at levels 6 and 9 is within 3% of zlib's at the same level, and that our sizes never grow from level 1 to 6 to 9 on those inputs.
- For every fixture input and 1,000 seeded inputs, at every level and wrapper, `StreamingDeflate` fed in chunks of every size from 1 to 64 with no flush gives exactly the bytes of the one-shot call; with a `flush()` after every chunk, the output decodes to the input, and after each flush, `StreamingInflate` fed everything so far has produced every byte fed so far.
- `scripts/gen-fixtures.py --verify` also has Python's `zlib` decode a committed sample of flushed streaming output (at least one stream per wrapper, with flushes at uneven offsets).
- The full fuzz (`FUZZ_COUNT=100000 swift test --filter M3Tests`) has been run on the final commit, in release mode, and `STATUS.md` records its count and time with no crash or hang.
- Every source file is under 400 lines, and `v0.2.0` is tagged on a commit whose CI is green on both platforms. Then list "Move to BITS-Freeware" under Needs the Maintainer again.

## M8: Meet the M7 gates, 0.2.1
Added 2026-12-12. `v0.2.0` was tagged before three of M7's "Done when" lines were met. `docs/PERF.md` records them:
- Decompression runs at about 31 MiB/s against zlib's 2,661 to 2,839, which is 1/90 of zlib. The gate is 1/15, so at least about 190 MiB/s on that Mac.
- Level-1 compression runs at 42.7 MiB/s against zlib's 168, which is 1/3.9. The gate is 1/3, so at least 56 MiB/s.
- Levels 6 and 9 come out 3.72% bigger than zlib's on the benchmark data, and they're almost the same size as level 1, so lazy matching is barely changing anything.

The tag can't be moved, so meet the gates and release 0.2.1. Work from measurement, not guesses:

1. **Profile first.** Add a release-mode microbenchmark for each stage on the same 50 MiB data: Huffman decode alone, copying matches alone, Adler-32 and CRC-32 alone, and the match finder alone. Record the numbers in `docs/PERF.md` before changing anything, and after every step.
2. **A fast decode loop.** `BitReader.ensure` loads one byte per pass, every `decode` call goes through `throws` and string-matched `catch`, the table entries are enums with payloads, and `emit` appends one byte at a time. Build the Huffman tables so a table index is the raw least-significant-first bits (reverse each code once when you build the table, never per symbol). Pack each entry into one integer (symbol, length, and a sub-table flag). Refill the 64-bit buffer eight bytes at a time. Add a fast loop that runs while at least 8 input bytes and 258 output bytes are left, with no `throws` and no bounds-checked appends inside it, writing through `withUnsafeMutableBufferPointer` into an output buffer sized ahead of time, and fall back to the careful loop near the ends. Copy a match with non-overlapping block copies when the distance is at least the length.
3. **Checksums.** Adler-32 with deferred modulo over blocks (already the 5,552-byte rule) and CRC-32 by slicing-by-8, each checked against zlib's value on every fixture.
4. **The match finder.** Use zlib's hash of three bytes with `head` and `prev` arrays sized once and reused, and compare matches eight bytes at a time. Then check why lazy matching barely changes the output size: on this data, levels 6 and 9 must come out within 3% of zlib's size, and smaller than level 1.
5. **Release 0.2.1.** Record the final release-mode numbers next to zlib's in `docs/PERF.md`, add a `CHANGELOG.md` entry, run the full fuzz again, and tag `v0.2.1`.

Done when:
- `docs/PERF.md` shows release-mode decompression of the 50 MiB data at no less than 1/15 of zlib's throughput, and level-1 compression at no less than 1/3 of zlib's level 1, measured in uncompressed bytes per second on the same Mac.
- The size test also runs on the 50 MiB benchmark data: levels 6 and 9 within 3% of zlib's size at the same level, and both smaller than level 1.
- Every M7 test still passes, the full fuzz (`FUZZ_COUNT=100000`, release mode) is recorded in `STATUS.md` for the final commit, every source file is under 400 lines, and `v0.2.1` is tagged on a commit whose CI is green on both platforms. Then change "Move to BITS-Freeware" under Needs the Maintainer to name `v0.2.1`.
