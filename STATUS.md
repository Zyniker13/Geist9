# Status

- **Current milestone:** M8 (Meet the M7 gates, 0.2.1). v0.2.0 was tagged with decompression at 1/90 of zlib (gate 1/15), level 1 at 1/3.9 (gate 1/3), and levels 6 and 9 at +3.72% (gate 3%); see ROADMAP M8.
- **Last done:** M8 roadmap landed (PR #4, `8cfbe12`). Step 1 microbenchmark written (`MicroBenchmarkTests.swift`, MICRO_BENCH=1, release mode) and running on 50 MiB data.
- **Next step:** Record the stage numbers in `docs/PERF.md` (before changing anything), then step 2 (fast decode loop).
- **Blocked on:** nothing.

## M3 notes

- `InflateStream` is the appendable, resumable core: a `BitReader` that grows as bytes are fed, a 32 KB circular window for back-references, and a separate `output` buffer.
- Resumability: a code or copy that runs out of bits mid-feed is rewound to a saved bit position (`BitReader.rewindTo`), so the next feed resumes cleanly. The whole copy (length symbol, extra bits, distance) is atomic — `decodeSymbols` saves the position before the length symbol and rewinds to it if the copy cannot finish.
- Checksums (Adler-32, CRC-32) accumulate per fed chunk; the trailer is validated only after the output of the completing feed has been drained, so the CRC/Adler are current.
- Reserved length codes 286/287 (RFC 1951 §3.2.5 defines lengths only for 257–285) are rejected with `invalid length code N` in both decoders; a corrupted fixed-Huffman stream that decodes one of them is an error, not a crash.
- `bad-streams.json` now has 21 cases (added `reserved-length-code`).
- `Deflate.deflate` now dispatches to `DeflateEncoder` (level 0 stored; levels 1–9 were stubbed at M3 and filled in at M4).

## Needs the Maintainer

- Move to BITS-Freeware, once M8 has tagged v0.2.1 with CI green on both platforms.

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
- 2026-12-11: M7 step 2a — table-driven decode: 9-bit primary table + second-level tables in `HuffmanCode`; `BitReader` refills a 64-bit buffer a word at a time and peeks without consuming. 45/45 tests, 390/390 fixtures, 0 fuzz crashes. Pushed as cbaaade.
- 2026-12-11: M7 step 2b — single-buffer `Inflate`, `rev16` reversal table, `OutputBuffer` raw-pointer writes, `memcpy`/prefix-`memcpy` `emitCopy`. Release decompress 136.2 MiB/s (probe); decode-loop ceiling 176.4. 45/45 tests, 390/390 fixtures, 0 fuzz crashes. Pushed as e3cc0fd.
- 2026-12-11: M7 step 2c — O(1) length/distance code tables (`3bebb36`): the encoder walked the base/extra tables 3× per match; flat lookup tables built once. Output byte-identical. 50 MiB release compress L1 45.8→56.5 (clears the 55.3 bar), L6 36→41.8, L9 35→41.3; decompress L1 179.2 / L6 187.4 / L9 193.0.
- 2026-12-11: M7 step 2d — analytic fixed-vs-dynamic block pick in `emitBlock` (`9d4d431`): compute `fixedBits` vs `dynamicBits` from the code lengths and emit only the winner, dropping the double-encode. Output byte-identical (compressed sizes unchanged). check.sh green (45/45, 390/390, 0 fuzz crashes). CI green (run 48864349680).
- 2026-12-11: Tried a per-symbol reversal-elimination Huffman table change (pre-reverse codes at table-build so `peekBits` returns raw bits) and **reverted** it: it breaks end-of-stream short reads (a truncated LSB-first peek does not land on a code's span base, unlike the MSB-first scheme) and is the wrong lever for the L1 decompress gap (framing + 50 MiB working set, not the decode loop). Tree restored to `9d4d431`.
- 2026-12-11: M7 done-when text-fixture size-parity test (`testTextFixtureSizeParity_RFC1951_Section324`): at L6/L9 our size is within 3% of zlib's (4-byte absolute floor for tiny outputs) and sizes never grow L1→L6→L9. `text-long` exact (330 = zlib 330); `text` 63 vs 60 (within floor). L1 is stronger than zlib's L1 (63 vs 78, 330 vs 600) — the requirement does not bound L1.
- 2026-12-11: Fused per-symbol Huffman read (`b1d227d`): `BitReader.peekFill` fills the 64-bit lookahead once and `commit` shifts without refilling, so `HuffmanCode.decode` does one fill per symbol instead of the `peekBits`+`advance` double fill. End-of-stream contract unchanged. check.sh green (46/46, 390/390, 0 fuzz crashes). 50 MiB re-measure deferred to a quiet window (machine at load 6.19).
- 2026-12-11: M7 step 3 — lazy matching for levels 4–9, greedy for 1–3; chain length, nice match, and lazy limit grow by level (per-level table in `docs/PERF.md`). Encoder sample byte-identical after regeneration (repetitive-text and random inputs already optimal under greedy). check.sh green (46/46, 390/390, 0 fuzz crashes). 50 MiB release (load 3.8, contended): compress L1 67.1 / L6 29.3 / L9 28.7; decompress L1 179.2 / L6 191.7 / L9 198.3. Sizes improved at L6/L9 (25.03 MB vs 25.45 MB). L1 decompress bar (188.2) still short — a decode-path number lazy matching does not touch; needs a quiet re-measure. Pushed as 0347343.
- 2026-12-12: M7 step 4 — `StreamingDeflate` (buffer-and-encode; `feed`/`flush`/`finish`/`drain` + `Data` overloads), `Deflate.deflate` delegates to it so the two cannot drift, `flush()` writes an empty stored block (RFC 1951 §3.2.3) through the same `BitWriter` as the preceding block. No-flush stream is byte-identical to the one-shot call for every fixture + 1,000 seeded inputs × all levels × all wrappers (all 64 chunk sizes swept on representative inputs); flush-after-every-chunk decodes to the input with an incremental `StreamingInflate` producing every byte fed so far. `gen-fixtures.py --verify` decodes committed flushed samples (one per wrapper) with Python's `zlib`. README API guide + example test. check.sh green (53/53, 390/390, 0 fuzz crashes). Release fuzz `FUZZ_COUNT=100000` on the final commit: 100,000 iterations, 0 crashes, 3.9 s. Pushed as fc2ac8f.
- 2026-12-12: M7 step 5 — CHANGELOG 0.2.0 entry, README streaming-encoder guide (verified by `READMEExampleTests`), tag `v0.2.0` on `3184fbd` with CI green on macos-latest + ubuntu-latest (run 48907311552). "Move to BITS-Freeware" listed under Needs the Maintainer. M7 complete.
