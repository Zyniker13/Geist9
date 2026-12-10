#!/bin/sh
# Run exactly what CI runs: build and test the package.
set -eu
cd "$(dirname "$0")/.."
swift build
swift test
