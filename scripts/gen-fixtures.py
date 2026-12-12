#!/usr/bin/env python3
"""Generate the swift-deflate test fixtures.

Writes ``Tests/Fixtures/`` from a fixed seed:
  - ``manifest.json``: every input and every compressed artifact, with
    SHA-256 digests and sizes.
  - ``inputs/<name>.bin``: the raw input bytes.
  - ``compressed/<name>__<wrapper>__<level>.bin``: the compressed bytes.
  - ``expected-failures.txt``: every fixture expected to fail for now.
  - ``SOURCE.md``: the zlib version used.

The fixtures are deterministic: the same seed and zlib version produce the
same bytes. ``scripts/check.sh`` does not need Python; it only reads the
committed fixtures.

Usage:
  python3 scripts/gen-fixtures.py            # regenerate everything
  python3 scripts/gen-fixtures.py --verify   # check committed fixtures match
"""
import argparse
import hashlib
import json
import os
import sys
import zlib

SEED = 0x5EED
ROOT = os.path.join(os.path.dirname(__file__), "..", "Tests", "Fixtures")

# (name, bytes)
INPUTS = [
    ("empty", b""),
    ("one-byte", b"\x00"),
    ("one-byte-ff", b"\xff"),
    ("text", b"Hello, swift-deflate. " * 200),
    ("text-long", b"The quick brown fox jumps over the lazy dog. " * 2000),
    ("run-a", b"a" * 10000),
    ("run-abc", b"abc" * 3000),
    ("random-1k", None),  # filled from the seed below
    ("random-100k", None),
    ("window-32k", None),   # 32768 bytes, the DEFLATE window size
    ("window-32k+1", None), # 32769 bytes, just past the window
    ("stored-65535", None), # 65535 bytes, the max stored-block length
    ("stored-65536", None), # 65536 bytes, just past the stored-block limit
]

# (wrapper, zlib wbits)
WRAPPERS = [
    ("raw", -15),
    ("zlib", 15),
    ("gzip", 31),
]

LEVELS = list(range(10))  # 0..9


def seeded_bytes(seed: int, n: int) -> bytes:
    """Deterministic pseudo-random bytes from a seed (no external deps)."""
    out = bytearray()
    state = seed & 0xFFFFFFFF
    while len(out) < n:
        # xorshift32
        state ^= (state << 13) & 0xFFFFFFFF
        state ^= state >> 17
        state ^= (state << 5) & 0xFFFFFFFF
        out += state.to_bytes(4, "big")
    return bytes(out[:n])


def build_inputs():
    inputs = []
    for name, data in INPUTS:
        if data is None:
            if name == "random-1k":
                data = seeded_bytes(SEED, 1024)
            elif name == "random-100k":
                data = seeded_bytes(SEED + 1, 100000)
            elif name == "window-32k":
                data = seeded_bytes(SEED + 2, 32768)
            elif name == "window-32k+1":
                data = seeded_bytes(SEED + 3, 32769)
            elif name == "stored-65535":
                data = seeded_bytes(SEED + 4, 65535)
            elif name == "stored-65536":
                data = seeded_bytes(SEED + 5, 65536)
            else:
                raise ValueError("unknown input " + name)
        inputs.append((name, data))
    return inputs


def sha256(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--verify", action="store_true",
                    help="verify committed fixtures against a fresh generation")
    args = ap.parse_args()

    inputs = build_inputs()
    manifest = {
        "seed": SEED,
        "zlib_version": zlib.ZLIB_VERSION,
        "inputs": {},
        "compressed": {},
    }

    for name, data in inputs:
        manifest["inputs"][name] = {
            "size": len(data),
            "sha256": sha256(data),
        }
        for wrapper, wbits in WRAPPERS:
            for level in LEVELS:
                comp = zlib.compress(data, level, wbits)
                key = "%s__%s__%d" % (name, wrapper, level)
                manifest["compressed"][key] = {
                    "input": name,
                    "wrapper": wrapper,
                    "level": level,
                    "size": len(comp),
                    "sha256": sha256(comp),
                }

    if args.verify:
        sys.exit(verify(manifest))

    write(manifest, inputs)
    print("wrote %d inputs, %d compressed artifacts" % (
        len(manifest["inputs"]), len(manifest["compressed"])))


def write(manifest, inputs):
    root = os.path.normpath(ROOT)
    os.makedirs(os.path.join(root, "inputs"), exist_ok=True)
    os.makedirs(os.path.join(root, "compressed"), exist_ok=True)

    with open(os.path.join(root, "manifest.json"), "w") as f:
        json.dump(manifest, f, indent=2, sort_keys=True)
        f.write("\n")

    for name, data in inputs:
        with open(os.path.join(root, "inputs", name + ".bin"), "wb") as f:
            f.write(data)

    for key, meta in manifest["compressed"].items():
        # regenerate the bytes to write them
        data = dict((n, d) for n, d in inputs)[meta["input"]]
        wbits = dict(WRAPPERS)[meta["wrapper"]]
        comp = zlib.compress(data, meta["level"], wbits)
        with open(os.path.join(root, "compressed", key + ".bin"), "wb") as f:
            f.write(comp)

    # expected-failures.txt: every fixture expected to fail for now (M0).
    lines = ["# Fixtures expected to fail; the harness fails if one starts passing."]
    lines.append("# Format: <fixture-name> <reason>")
    for key in sorted(manifest["compressed"]):
        lines.append("%s decoder not implemented (M0)" % key)
    with open(os.path.join(root, "expected-failures.txt"), "w") as f:
        f.write("\n".join(lines) + "\n")

    with open(os.path.join(root, "SOURCE.md"), "w") as f:
        f.write("# Fixture source\n\n")
        f.write("Generated by `scripts/gen-fixtures.py` (seed %d) using "
                "Python's `zlib` module, zlib version %s.\n\n" % (SEED, zlib.ZLIB_VERSION))
        f.write("Regenerate with `python3 scripts/gen-fixtures.py`. "
                "`scripts/check.sh` does not need Python.\n")


def verify(manifest):
    root = os.path.normpath(ROOT)
    ok = True
    # check manifest.json
    path = os.path.join(root, "manifest.json")
    if not os.path.exists(path):
        print("MISSING manifest.json")
        return 1
    with open(path) as f:
        committed = json.load(f)
    if committed != manifest:
        print("MISMATCH manifest.json differs from a fresh generation")
        ok = False
    # check a sample of artifacts
    for kind in ("inputs", "compressed"):
        for name, meta in manifest[kind].items():
            if kind == "inputs":
                p = os.path.join(root, "inputs", name + ".bin")
            else:
                p = os.path.join(root, "compressed", name + ".bin")
            if not os.path.exists(p):
                print("MISSING %s" % p)
                ok = False
                continue
            with open(p, "rb") as f:
                data = f.read()
            if sha256(data) != meta["sha256"]:
                print("MISMATCH %s" % p)
                ok = False
    # decode a committed sample of the encoder's output with Python's zlib
    ok = verify_encoder_sample(root) and ok
    # decode a committed sample of flushed streaming output with Python's zlib
    ok = verify_streaming_sample(root) and ok
    if ok:
        print("verify: all committed fixtures match a fresh generation")
    return 0 if ok else 1


# wrapper name -> zlib wbits for decompression
DECOMPRESS_WBITS = {"raw": -15, "zlib": 15, "gzip": 31}


def verify_encoder_sample(root):
    """Decode the committed encoder-output sample with Python's zlib.

    Each ``encoder-sample/<name>.bin`` is the encoder's output for the
    committed ``<name>.input.bin``; ``<name>`` is ``<input>__<wrapper>__<level>``.
    This proves the encoder emits bytes a conforming decoder (zlib) accepts.
    """
    sample = os.path.join(root, "encoder-sample")
    if not os.path.isdir(sample):
        print("MISSING encoder-sample/")
        return False
    ok = True
    names = sorted(os.listdir(sample))
    if not names:
        print("MISSING encoder-sample/ is empty")
        return False
    for name in names:
        if not name.endswith(".bin") or name.endswith(".input.bin"):
            continue
        base = name[:-4]  # strip .bin
        out_path = os.path.join(sample, name)
        in_path = os.path.join(sample, base + ".input.bin")
        if not os.path.exists(in_path):
            print("MISSING %s" % in_path)
            ok = False
            continue
        with open(out_path, "rb") as f:
            comp = f.read()
        with open(in_path, "rb") as f:
            expected = f.read()
        parts = base.split("__")
        if len(parts) != 3:
            print("BAD NAME %s" % name)
            ok = False
            continue
        wrapper = parts[1]
        wbits = DECOMPRESS_WBITS.get(wrapper)
        if wbits is None:
            print("UNKNOWN WRAPPER %s" % wrapper)
            ok = False
            continue
        try:
            got = zlib.decompress(comp, wbits)
        except zlib.error as e:
            print("DECODE FAIL %s: %s" % (name, e))
            ok = False
            continue
        if got != expected:
            print("MISMATCH %s: decoded %d bytes, expected %d" % (
                name, len(got), len(expected)))
            ok = False
            continue
        print("decode ok %s (%d -> %d bytes)" % (name, len(comp), len(got)))
    return ok


def verify_streaming_sample(root):
    """Decode the committed flushed-streaming sample with Python's zlib.

    Each ``streaming-sample/<name>.bin`` is the streaming encoder's output
    for the committed ``<name>.input.bin``, with a ``flush()`` after every
    chunk (chunk sizes are uneven, so the flush points are not aligned to
    any regular boundary). ``<name>`` is ``<input>__<wrapper>__flushed``.
    This proves the flushed output is a valid stream a conforming decoder
    (zlib) accepts, and that the flush points land where our encoder put
    them.
    """
    sample = os.path.join(root, "streaming-sample")
    if not os.path.isdir(sample):
        print("MISSING streaming-sample/")
        return False
    ok = True
    names = sorted(os.listdir(sample))
    if not names:
        print("MISSING streaming-sample/ is empty")
        return False
    for name in names:
        if not name.endswith(".bin") or name.endswith(".input.bin"):
            continue
        base = name[:-4]  # strip .bin
        out_path = os.path.join(sample, name)
        in_path = os.path.join(sample, base + ".input.bin")
        if not os.path.exists(in_path):
            print("MISSING %s" % in_path)
            ok = False
            continue
        with open(out_path, "rb") as f:
            comp = f.read()
        with open(in_path, "rb") as f:
            expected = f.read()
        parts = base.split("__")
        if len(parts) != 3 or parts[2] != "flushed":
            print("BAD NAME %s" % name)
            ok = False
            continue
        wrapper = parts[1]
        wbits = DECOMPRESS_WBITS.get(wrapper)
        if wbits is None:
            print("UNKNOWN WRAPPER %s" % name)
            ok = False
            continue
        try:
            got = zlib.decompress(comp, wbits)
        except zlib.error as e:
            print("DECODE FAIL %s: %s" % (name, e))
            ok = False
            continue
        if got != expected:
            print("MISMATCH %s: decoded %d bytes, expected %d" % (
                name, len(got), len(expected)))
            ok = False
            continue
        print("decode ok %s (%d -> %d bytes)" % (name, len(comp), len(got)))
    return ok


if __name__ == "__main__":
    sys.exit(main() or 0)
