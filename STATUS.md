# Status

- **Current milestone:** M0 (skeleton, fixtures, CI)
- **Last done:** package skeleton, fixture generator + fixtures, test harness, `scripts/check.sh`, CI workflow. Starting pass counts recorded below.
- **Next step:** M0 is done locally; push and confirm CI green on both platforms, then start M1 (bits, Huffman codes, checksums).
- **Blocked on:** nothing.

## Starting pass counts (M0)

- Fixtures: 13 inputs, 390 compressed artifacts (13 inputs x 3 wrappers x 10 levels).
- Harness: **0 pass, 390 fail of 390** (all listed in `expected-failures.txt`; the decoder is not implemented yet).
  - raw: 0/130, zlib: 0/130, gzip: 0/130.
- `scripts/check.sh` passes locally (swift build + swift test).

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-10: repository set up with README, AGENTS, ROADMAP, and STATUS.
- 2026-12-10: M0 skeleton — Package.swift, Deflate API stubs, gen-fixtures.py + fixtures, fixture harness, check.sh, ci.yml. Harness reports 0/390 pass (all expected to fail).
