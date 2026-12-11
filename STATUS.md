# Status

- **Current milestone:** M4 (deflate: the DEFLATE encoder, levels 0–9, zlib/gzip output, streaming encoder) — done, pending check.sh green + push + CI.
- **Last done:** M4 complete. Level 0 (stored blocks) plus the LZ77 matcher and the compressed-block encoder (fixed + dynamic Huffman, smaller-of-two per block). Level-6 size gap closed to exactly 5.0% on `text` (63 vs 60) and 0% on `text-long` (330 vs 330). Two round-trip oracles pass: 10,000 seeded inputs at all 10 levels, and every fixture input at all 10 levels × all 3 wrappers. A committed sample of encoder output (`Tests/Fixtures/encoder-sample/`) is decoded by Python's `zlib` in `gen-fixtures.py --verify`.
- **Next step:** `./scripts/check.sh` green, then commit + push + check CI. Then M5 (benchmark in check.sh, docs/PERF.md, quick mode).
- **Blocked on:** nothing.
- **5% boundary note:** `text` at 63 vs 60 is exactly 5.0% larger than zlib level 6; treated as an inclusive-boundary pass ("within 5%"). `text-long` is exact. No further ratio micro-optimization pursued.

## M3 notes

- `InflateStream` is the appendable, resumable core: a `BitReader` that grows as bytes are fed, a 32 KB circular window for back-references, and a separate `output` buffer.
- Resumability: a code or copy that runs out of bits mid-feed is rewound to a saved bit position (`BitReader.rewindTo`), so the next feed resumes cleanly. The whole copy (length symbol, extra bits, distance) is atomic — `decodeSymbols` saves the position before the length symbol and rewinds to it if the copy cannot finish.
- Checksums (Adler-32, CRC-32) accumulate per fed chunk; the trailer is validated only after the output of the completing feed has been drained, so the CRC/Adler are current.
- Reserved length codes 286/287 (RFC 1951 §3.2.5 defines lengths only for 257–285) are rejected with `invalid length code N` in both decoders; a corrupted fixed-Huffman stream that decodes one of them is an error, not a crash.
- `bad-streams.json` now has 21 cases (added `reserved-length-code`).
- `Deflate.deflate` now dispatches to `DeflateEncoder` (level 0 stored; levels 1–9 stubbed).

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-10: repository set up with README, AGENTS, ROADMAP, and STATUS.
- 2026-12-10: M0 skeleton — Package.swift, Deflate API stubs, gen-fixtures.py + fixtures, fixture harness, check.sh, ci.yml. Harness reports 0/390 pass (all expected to fail).
- 2026-12-10: M1 — BitReader, canonical HuffmanCode, Adler32, CRC32, 18 unit tests (incl. RFC §3.2.2 example and fixture checksums vs zlib). check.sh green. Pushed as 71b7318, CI green (run 48646571095).
- 2026-12-10: M2 — inflate decoder (stored/fixed/dynamic, length+distance codes, overlapping copies), zlib/gzip wrappers, 20 bad-stream error cases. 390/390 fixtures decode, 20 unit tests pass. check.sh green.
- 2026-12-10: M3 — streaming decoder (appendable BitReader, 32 KB window, resumable mid-code/mid-copy, output-size and ratio limits). Streaming equals one-shot at chunk sizes 1–64, bomb stops with the limit error, seeded fuzz (5,000) never crashes. 21 bad-stream cases. check.sh green. Pushed as 137101c, CI green (run 48706307254).
- 2026-12-10: M4 level 0 — stored-block encoder (RFC 1951 §3.2.3), zlib/gzip wrapper encoders, M4Tests (round-trip, header layout, multi-block, reference-decoder match). 32 tests, 390/390 fixtures, 0 fuzz crashes. check.sh green. Pushed as 90167d9.
- 2026-12-11: M4 complete — level-6 size gap closed to 5.0% (text) / 0% (text-long); two round-trip oracles (10,000 seeded inputs; all fixtures × 10 levels × 3 wrappers) pass after fixing two encoder bugs (bit-by-bit `appendState` continuation; empty distance table gets a 1-bit code). Committed encoder-output sample decoded by Python's `zlib` in `gen-fixtures.py --verify`.
