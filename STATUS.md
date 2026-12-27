# Status

- **Current milestone:** M1
- **Last done:** placeholder decoders removed; compressed blocks are a clean error until M2 (2026-12-27).
- **Next step:** M1: the checksum is XXH32 (4 bytes, truncated XXH64) per the reference; verify and fix, then decode every reference and corpus file that uses only raw/RLE blocks.
- **Blocked on:** nothing.

## Starting pass counts

- Conformance: 12 cases in expected.json (4 decompression, 3 decompression-error, 4 compression, 1 dictionary), all failing (decoder not implemented).
- Corpus: 2,500 frames (2,000 without a dictionary, 500 with), all verified with the reference tool.
- Tests: 2 tests pass (smoke, conformance harness loads).

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-27: repository set up with README, AGENTS, ROADMAP, and STATUS.
- 2026-12-27: vendored zstd v1.5.7 (commit f8745da6) with SOURCE.md; built the reference tools (zstd CLI, decodecorpus) with scripts/build-reference.sh; generated 2,500-frame corpus with scripts/make-corpus.sh; created expected.json with 12 conformance cases; added the conformance harness; CI green on both platforms.
