#!/usr/bin/env bash
# Run exactly what CI runs: build the reference tools, run the test suite
# with a time limit. Nothing in the repository names a path outside it.
set -euo pipefail
cd "$(dirname "$0")/.."

# Build the reference tools (zstd and decodecorpus) into .build/reference.
scripts/build-reference.sh >/dev/null

python3 scripts/run-bounded.py "${TEST_TIMEOUT:-600}" swift test
