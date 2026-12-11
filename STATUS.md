# Status

- **Current milestone:** M2 (inflate: stored/fixed/dynamic blocks, length+distance codes, overlapping copies, zlib/gzip wrappers).
- **Last done:** M2 complete — the inflate decoder and the zlib/gzip wrappers. All 390 fixtures decode (raw 130/130, zlib 130/130, gzip 130/130). 20 unit tests pass, including 20 hand-crafted malformed streams in `Tests/Fixtures/bad-streams.json` that each must throw a specific error.
- **Next step:** M3 (compression: the DEFLATE encoder, stored/fixed/dynamic blocks, levels 0–9, zlib/gzip output).
- **Blocked on:** nothing.

## M2 notes

- Two whole-table defects found and fixed against the RFC, not per fixture:
  - `lengthBase[28]` was `(251, 11)`; RFC 1951 §3.2.5 says code 285 is length 258 with 0 extra bits → `(258, 0)`.
  - `codeLengthOrder` was scrambled; RFC 1951 §3.2.7 order is `16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15`.
- `expected-failures.txt` is now empty (all 390 pass), restoring the harness's regression role.
- `bad-streams.json` covers the whole error surface: reserved block type, stored LEN/NLEN and truncation, over-subscribed and empty Huffman, code-length repeat with no previous length, dynamic code counts out of range, distance exceeds output, fixed-block truncation, and every zlib/gzip header and checksum check.
- `Deflate.deflate` still throws `.notImplemented` (compression is M3).

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-10: repository set up with README, AGENTS, ROADMAP, and STATUS.
- 2026-12-10: M0 skeleton — Package.swift, Deflate API stubs, gen-fixtures.py + fixtures, fixture harness, check.sh, ci.yml. Harness reports 0/390 pass (all expected to fail).
- 2026-12-10: M1 — BitReader, canonical HuffmanCode, Adler32, CRC32, 18 unit tests (incl. RFC §3.2.2 example and fixture checksums vs zlib). check.sh green. Pushed as 71b7318, CI green (run 48646571095).
- 2026-12-10: M2 — inflate decoder (stored/fixed/dynamic, length+distance codes, overlapping copies), zlib/gzip wrappers, 20 bad-stream error cases. 390/390 fixtures decode, 20 unit tests pass. check.sh green.
