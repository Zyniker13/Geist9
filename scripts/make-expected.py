#!/usr/bin/env python3
"""Generate expected.json for the conformance harness.

Walks the vendored reference test files, records what each one should do
(decode successfully, or fail with an error), and writes the result to
Tests/Conformance/expected.json.

The harness (Tests/Conformance/ConformanceTests.swift) reads this file and
checks the library against it. Every case starts as a failure until the
decoder implements it; the harness fails on any failing case the expected-
failures list doesn't name, and on any listed case that passes.
"""

import json
import os
import subprocess
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ZSTD = os.path.join(REPO, ".build", "reference", "zstd")
GOLDEN_DEC = os.path.join(REPO, "vendor/zstd/tests/golden-decompression")
GOLDEN_ERR = os.path.join(REPO, "vendor/zstd/tests/golden-decompression-errors")
GOLDEN_COMP = os.path.join(REPO, "vendor/zstd/tests/golden-compression")
GOLDEN_DICT = os.path.join(REPO, "vendor/zstd/tests/golden-dictionaries")
OUT = os.path.join(REPO, "Tests/Conformance/expected.json")


def run(cmd):
    """Run a command, return (returncode, stdout, stderr)."""
    p = subprocess.run(cmd, capture_output=True)
    return p.returncode, p.stdout, p.stderr


def main():
    cases = []

    # golden-decompression: every file decodes successfully.
    if os.path.isdir(GOLDEN_DEC):
        for name in sorted(os.listdir(GOLDEN_DEC)):
            path = os.path.join(GOLDEN_DEC, name)
            if not os.path.isfile(path):
                continue
            rc, out, err = run([ZSTD, "-t", path])
            cases.append({
                "file": os.path.relpath(path, REPO),
                "type": "decompression",
                "expected": "success",
                "reference_rc": rc,
            })

    # golden-decompression-errors: every file fails to decode.
    if os.path.isdir(GOLDEN_ERR):
        for name in sorted(os.listdir(GOLDEN_ERR)):
            path = os.path.join(GOLDEN_ERR, name)
            if not os.path.isfile(path) or name.startswith("."):
                continue
            rc, out, err = run([ZSTD, "-t", path])
            cases.append({
                "file": os.path.relpath(path, REPO),
                "type": "decompression-error",
                "expected": "failure",
                "reference_rc": rc,
            })

    # golden-compression: files are decompressed and re-compressed.
    if os.path.isdir(GOLDEN_COMP):
        for name in sorted(os.listdir(GOLDEN_COMP)):
            path = os.path.join(GOLDEN_COMP, name)
            if not os.path.isfile(path):
                continue
            # The reference test does: zstd -c -r <dir> | zstd -t
            rc, out, err = run([ZSTD, "-c", path])
            # If it's a compressed file, decompress it; if it's a raw file,
            # compress it. The reference test treats all as raw inputs to
            # compress, but some are already compressed. We just record that
            # the reference tool processes it.
            cases.append({
                "file": os.path.relpath(path, REPO),
                "type": "compression",
                "expected": "success",
                "reference_rc": rc,
            })

    # golden-dictionaries: the dictionary file is used to compress/decompress.
    if os.path.isdir(GOLDEN_DICT):
        for name in sorted(os.listdir(GOLDEN_DICT)):
            path = os.path.join(GOLDEN_DICT, name)
            if not os.path.isfile(path):
                continue
            cases.append({
                "file": os.path.relpath(path, REPO),
                "type": "dictionary",
                "expected": "success",
                "reference_rc": 0,
            })

    with open(OUT, "w") as f:
        json.dump(cases, f, indent=2)
        f.write("\n")

    print(f"wrote {len(cases)} cases to {OUT}")


if __name__ == "__main__":
    main()
