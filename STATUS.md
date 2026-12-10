# Status

- **Current milestone:** M2 (inflate: stored/fixed/dynamic blocks, length+distance codes, overlapping copies, zlib/gzip wrappers).
- **Last done:** M1 pushed as 71b7318, CI green on both platforms (run 48646571095). M1 = `BitReader`, `HuffmanCode` (canonical, table keyed by length), `Adler32`, `CRC32`, 18 unit tests including the RFC 1951 §3.2.2 example and Adler-32/CRC-32 matching zlib for all 13 fixture inputs.
- **Next step:** start M2 — the inflate decoder. Begin with the block structure (stored, fixed, dynamic) and the length/distance code tables, then wire the zlib/gzip wrappers.
- **Blocked on:** nothing.

## M1 notes

- `BitReader` convention: first bit read is the MSB of the returned value (Huffman convention); bits consumed LSB-first within each byte (RFC 1951 §3.1.1).
- `HuffmanCode` decode table keyed by (length, code) to respect the prefix-free property; code assignment is canonical (next code starts at the first code of its length).
- Adler-32 reduces mod 65521 every iteration (the fixture test caught a `UInt32` overflow on the 100k input when the reduction was done only at the end).
- `swift test`: 18 tests, 0 failures. Fixture harness still 0/390 (expected — the decoder lands in M2).

## Starting pass counts (M0)

- Fixtures: 13 inputs, 390 compressed artifacts (13 inputs x 3 wrappers x 10 levels).
- Harness: **0 pass, 390 fail of 390** (all listed in `expected-failures.txt`; the decoder is not implemented yet).
  - raw: 0/130, zlib: 0/130, gzip: 0/130.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-10: repository set up with README, AGENTS, ROADMAP, and STATUS.
- 2026-12-10: M0 skeleton — Package.swift, Deflate API stubs, gen-fixtures.py + fixtures, fixture harness, check.sh, ci.yml. Harness reports 0/390 pass (all expected to fail).
- 2026-12-10: M1 — BitReader, canonical HuffmanCode, Adler32, CRC32, 18 unit tests (incl. RFC §3.2.2 example and fixture checksums vs zlib). check.sh green.
