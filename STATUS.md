# Status

- **Current milestone:** M7, close the gaps for 0.2.0 (see ROADMAP.md). Start with step 1.
- **Last done:** M7 step 1, honest benchmark numbers. Both sides now report uncompressed MiB/s on byte-identical 3-part data (text / 300-word vocab / xorshift32, seed 0x5EED, verified by SHA-256). 50 MiB release: swift L1 42.7/30.9, L6 33.6/31.9, L9 33.1/31.7 MiB/s (compress/decompress); zlib L1 168/2839, L6 66/2783, L9 63/2661. Size gap L6/L9 +3.72%. Pushed as eced061.
- **Next step:** M7 step 2, table-driven decoding — replace `HuffmanCode.decode`'s bit-at-a-time dictionary lookup with a 9/10-bit primary table plus second-level tables, and a `BitReader` that refills a 64-bit buffer a word at a time and peeks without consuming. Target: decompression at least 1/15 of zlib.
- **Blocked on:** nothing.

## M3 notes

- `InflateStream` is the appendable, resumable core: a `BitReader` that grows as bytes are fed, a 32 KB circular window for back-references, and a separate `output` buffer.
- Resumability: a code or copy that runs out of bits mid-feed is rewound to a saved bit position (`BitReader.rewindTo`), so the next feed resumes cleanly. The whole copy (length symbol, extra bits, distance) is atomic — `decodeSymbols` saves the position before the length symbol and rewinds to it if the copy cannot finish.
- Checksums (Adler-32, CRC-32) accumulate per fed chunk; the trailer is validated only after the output of the completing feed has been drained, so the CRC/Adler are current.
- Reserved length codes 286/287 (RFC 1951 §3.2.5 defines lengths only for 257–285) are rejected with `invalid length code N` in both decoders; a corrupted fixed-Huffman stream that decodes one of them is an error, not a crash.
- `bad-streams.json` now has 21 cases (added `reserved-length-code`).
- `Deflate.deflate` now dispatches to `DeflateEncoder` (level 0 stored; levels 1–9 were stubbed at M3 and filled in at M4).

## Needs the Maintainer

- Nothing until M7 is done.

## Log

- 2026-12-10: repository set up with README, AGENTS, ROADMAP, and STATUS.
- 2026-12-10: M0 skeleton — Package.swift, Deflate API stubs, gen-fixtures.py + fixtures, fixture harness, check.sh, ci.yml. Harness reports 0/390 pass (all expected to fail).
- 2026-12-10: M1 — BitReader, canonical HuffmanCode, Adler32, CRC32, 18 unit tests (incl. RFC §3.2.2 example and fixture checksums vs zlib). check.sh green. Pushed as 71b7318, CI green (run 48646571095).
- 2026-12-10: M2 — inflate decoder (stored/fixed/dynamic, length+distance codes, overlapping copies), zlib/gzip wrappers, 20 bad-stream error cases. 390/390 fixtures decode, 20 unit tests pass. check.sh green.
- 2026-12-10: M3 — streaming decoder (appendable BitReader, 32 KB window, resumable mid-code/mid-copy, output-size and ratio limits). Streaming equals one-shot at chunk sizes 1–64, bomb stops with the limit error, seeded fuzz (5,000) never crashes. 21 bad-stream cases. check.sh green. Pushed as 137101c, CI green (run 48706307254).
- 2026-12-10: M4 level 0 — stored-block encoder (RFC 1951 §3.2.3), zlib/gzip wrapper encoders, M4Tests (round-trip, header layout, multi-block, reference-decoder match). 32 tests, 390/390 fixtures, 0 fuzz crashes. check.sh green. Pushed as 90167d9.
- 2026-12-11: M4 complete — level-6 size gap closed to 5.0% (text) / 0% (text-long); two round-trip oracles (10,000 seeded inputs; all fixtures × 10 levels × 3 wrappers) pass after fixing two encoder bugs (bit-by-bit `appendState` continuation; empty distance table gets a 1-bit code). Committed encoder-output sample decoded by Python's `zlib` in `gen-fixtures.py --verify`. Pushed as 70679ec.
- 2026-12-11: M5 — benchmark (50 MiB mixed data, levels 1/6/9) next to Python's `zlib` in `docs/PERF.md`; `scripts/bench-zlib.py` + `BenchmarkTests` share the data recipe; `check.sh` runs the quick 1 MiB mode. Pushed as 1c5549c.
- 2026-12-11: M6 — README API guide with `READMEExampleTests` (examples run against the real API) and `CHANGELOG.md` (0.1.0). Pushed as dc82f66; tag `v0.1.0` on b9394e0, CI green on macos-latest + ubuntu-latest (run 48727112164). All milestones done.
- 2026-12-11: M7 step 1 — honest benchmark: both sides report uncompressed MiB/s on byte-identical 3-part data (text / 300-word vocab / xorshift32, seed 0x5EED, verified by SHA-256). 50 MiB release: swift L1 42.7/30.9, L6 33.6/31.9, L9 33.1/31.7; zlib L1 168/2839, L6 66/2783, L9 63/2661. Size gap L6/L9 +3.72%. Pushed as eced061.
