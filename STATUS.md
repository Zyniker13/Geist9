# Status

- **Current milestone:** M4 (deflate: the DEFLATE encoder, levels 0–9, zlib/gzip output, streaming encoder).
- **Last done:** M3 complete — the streaming decoder. `StreamingInflate` takes input in chunks of any size, keeps only the 32 KB window, reports bytes used, and enforces the output-size and ratio limits. Streaming equals one-shot for every fixture at every chunk size 1–64; a decompression bomb stops with the limit error; a seeded fuzz (5,000 in `check.sh`) shows every input decoding or erroring, never a crash or hang.
- **Next step:** M4 (compression).
- **Blocked on:** nothing.

## M3 notes

- `InflateStream` is the appendable, resumable core: a `BitReader` that grows as bytes are fed, a 32 KB circular window for back-references, and a separate `output` buffer.
- Resumability: a code or copy that runs out of bits mid-feed is rewound to a saved bit position (`BitReader.rewindTo`), so the next feed resumes cleanly. The whole copy (length symbol, extra bits, distance) is atomic — `decodeSymbols` saves the position before the length symbol and rewinds to it if the copy cannot finish.
- Checksums (Adler-32, CRC-32) accumulate per fed chunk; the trailer is validated only after the output of the completing feed has been drained, so the CRC/Adler are current.
- Reserved length codes 286/287 (RFC 1951 §3.2.5 defines lengths only for 257–285) are rejected with `invalid length code N` in both decoders; a corrupted fixed-Huffman stream that decodes one of them is an error, not a crash.
- `bad-streams.json` now has 21 cases (added `reserved-length-code`).
- `Deflate.deflate` still throws `.notImplemented` (compression is M4).

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-10: repository set up with README, AGENTS, ROADMAP, and STATUS.
- 2026-12-10: M0 skeleton — Package.swift, Deflate API stubs, gen-fixtures.py + fixtures, fixture harness, check.sh, ci.yml. Harness reports 0/390 pass (all expected to fail).
- 2026-12-10: M1 — BitReader, canonical HuffmanCode, Adler32, CRC32, 18 unit tests (incl. RFC §3.2.2 example and fixture checksums vs zlib). check.sh green. Pushed as 71b7318, CI green (run 48646571095).
- 2026-12-10: M2 — inflate decoder (stored/fixed/dynamic, length+distance codes, overlapping copies), zlib/gzip wrappers, 20 bad-stream error cases. 390/390 fixtures decode, 20 unit tests pass. check.sh green.
- 2026-12-10: M3 — streaming decoder (appendable BitReader, 32 KB window, resumable mid-code/mid-copy, output-size and ratio limits). Streaming equals one-shot at chunk sizes 1–64, bomb stops with the limit error, seeded fuzz (5,000) never crashes. 21 bad-stream cases. check.sh green. Pushed as 137101c, CI green (run 48706307254).
