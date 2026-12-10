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
