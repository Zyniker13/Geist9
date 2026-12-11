#!/bin/sh
# Run exactly what CI runs: build and test the package.
set -eu
cd "$(dirname "$0")/.."
swift build
python3 scripts/run-bounded.py "${TEST_TIMEOUT:-1800}" swift test
# Quick benchmark (1 MiB) so CI records throughput; the full 50 MiB run is
# local-only (BENCH_FULL=1). See docs/PERF.md.
BENCH_QUICK=1 python3 scripts/run-bounded.py "${TEST_TIMEOUT:-1800}" swift test --filter BenchmarkTests
