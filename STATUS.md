# Status

- **Current milestone:** M7, close the gaps for 0.2.0 (see ROADMAP.md). Start with step 1.
- **Last done:** M7 step 2. Table-driven decode (`cbaaade`), single-buffer `Inflate` + `OutputBuffer` raw-pointer writes (`e3cc0fd`), O(1) length/distance code tables (`3bebb36`), analytic fixed-vs-dynamic block pick in `emitBlock` (`9d4d431`, output byte-identical, check.sh green, CI green run 48864349680). 50 MiB same-machine release (quiet, `3bebb36`): compress L1 56.5, L6 41.8, L9 41.3 MiB/s; decompress L1 179.2 / L6 187.4 / L9 193.0. zlib L1 166 compress / 2823 decompress.
- **Next step:** M7 done-when bars (50 MiB, same machine): decompress ≥ 1/15 zlib → L1 188.2 (FAIL), L6 187.1 (PASS), L9 178.7 (PASS); compress L1 ≥ 1/3 zlib L1 → 55.3 (PASS). **Quiet-machine re-measure (load 2.19, 2026-12-11 15:42) confirms the L1 decompress gap is real, not noise: 174.5 vs 188.2 (≈7% short); L6 194.3, L9 194.0 both pass.** Compress also improved on the quiet machine (L1 74.8, L6 50.1, L9 49.5). The L1 decompress shortfall is the one clear M7 failure. The per-symbol reversal-elimination table change was tried and **reverted**: it breaks end-of-stream short reads (a truncated LSB-first peek does not land on a code's span base, unlike the MSB-first scheme) and is the wrong lever — at 1 MiB raw inflate hits 198–201 (above the bar) but the zlib-wrapped 50 MiB number is 174.5, so the gap is framing (zlib header + Adler-32 over 50 MiB) plus a 50 MiB working-set/cache effect, not the decode loop. **Text-fixture size-parity test added** (`testTextFixtureSizeParity_RFC1951_Section324` in M4Tests): at L6/L9 our size is within 3% of zlib's (with a 4-byte absolute floor for tiny outputs) and sizes never grow L1→L6→L9. `text-long` (90 KB) is exact (330 = zlib's 330); `text` (300 B) is 63 vs zlib's 60 (within the floor). L1 is *stronger* than zlib's L1 (63 vs 78, 330 vs 600) — the requirement does not bound L1.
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
- 2026-12-11: M7 step 2a — table-driven decode: 9-bit primary table + second-level tables in `HuffmanCode`; `BitReader` refills a 64-bit buffer a word at a time and peeks without consuming. 45/45 tests, 390/390 fixtures, 0 fuzz crashes. Pushed as cbaaade.
- 2026-12-11: M7 step 2b — single-buffer `Inflate`, `rev16` reversal table, `OutputBuffer` raw-pointer writes, `memcpy`/prefix-`memcpy` `emitCopy`. Release decompress 136.2 MiB/s (probe); decode-loop ceiling 176.4. 45/45 tests, 390/390 fixtures, 0 fuzz crashes. Pushed as e3cc0fd.
- 2026-12-11: M7 step 2c — O(1) length/distance code tables (`3bebb36`): the encoder walked the base/extra tables 3× per match; flat lookup tables built once. Output byte-identical. 50 MiB release compress L1 45.8→56.5 (clears the 55.3 bar), L6 36→41.8, L9 35→41.3; decompress L1 179.2 / L6 187.4 / L9 193.0.
- 2026-12-11: M7 step 2d — analytic fixed-vs-dynamic block pick in `emitBlock` (`9d4d431`): compute `fixedBits` vs `dynamicBits` from the code lengths and emit only the winner, dropping the double-encode. Output byte-identical (compressed sizes unchanged). check.sh green (45/45, 390/390, 0 fuzz crashes). CI green (run 48864349680).
- 2026-12-11: Tried a per-symbol reversal-elimination Huffman table change (pre-reverse codes at table-build so `peekBits` returns raw bits) and **reverted** it: it breaks end-of-stream short reads (a truncated LSB-first peek does not land on a code's span base, unlike the MSB-first scheme) and is the wrong lever for the L1 decompress gap (framing + 50 MiB working set, not the decode loop). Tree restored to `9d4d431`.
- 2026-12-11: M7 done-when text-fixture size-parity test (`testTextFixtureSizeParity_RFC1951_Section324`): at L6/L9 our size is within 3% of zlib's (4-byte absolute floor for tiny outputs) and sizes never grow L1→L6→L9. `text-long` exact (330 = zlib 330); `text` 63 vs 60 (within floor). L1 is stronger than zlib's L1 (63 vs 78, 330 vs 600) — the requirement does not bound L1.
