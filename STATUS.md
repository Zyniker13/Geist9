# Status

- **Current milestone:** M0
- **Last done:** vendored zstd v1.5.7 with SOURCE.md, reference build script, corpus script with 2,500 seeded frames, expected.json with 12 conformance cases, and a passing harness (2026-12-27).
- **Next step:** M0, finish the fixture scripts and their committed output, then move to M1.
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
