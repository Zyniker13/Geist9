#!/usr/bin/env python3
"""Benchmark Python's zlib on the same mixed data the Swift benchmark uses.

Data recipe (must match Tests/DeflateTests/BenchmarkTests.swift exactly):
  - 50 MiB total (50 * 1024 * 1024 bytes)
  - first half: the 44-byte string "The quick brown fox jumps over the lazy dog. " repeated
  - second half: xorshift32 with seed 0x5EED, 4 bytes per round, big-endian

Usage:
  python3 scripts/bench-zlib.py            # full 50 MiB
  python3 scripts/bench-zlib.py --quick    # 1 MiB (matches the Swift quick mode)

Prints one line per (level, operation) with the throughput in MiB/s.
"""
import argparse
import os
import sys
import time
import zlib

SEED = 0x5EED
TEXT = b"The quick brown fox jumps over the lazy dog. "


def xorshift32(seed, n):
    """n bytes from xorshift32, 4 bytes per round, big-endian."""
    out = bytearray()
    state = seed
    while len(out) < n:
        state ^= (state << 13) & 0xFFFFFFFF
        state ^= state >> 17
        state ^= (state << 5) & 0xFFFFFFFF
        out += state.to_bytes(4, "big")
    return bytes(out[:n])


def make_data(size):
    half = size // 2
    text = (TEXT * (half // len(TEXT) + 1))[:half]
    return text + xorshift32(SEED, size - half)


def bench_compress(data, level):
    c = zlib.compressobj(level)
    t0 = time.perf_counter()
    out = c.compress(data) + c.flush()
    dt = time.perf_counter() - t0
    return out, dt


def bench_decompress(comp):
    t0 = time.perf_counter()
    out = zlib.decompress(comp)
    dt = time.perf_counter() - t0
    return len(out), dt


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--quick", action="store_true", help="use 1 MiB instead of 50 MiB")
    args = ap.parse_args()
    size = 1024 * 1024 if args.quick else 50 * 1024 * 1024
    data = make_data(size)
    print("zlib %s, %d MiB mixed data" % (zlib.ZLIB_VERSION, size // (1024 * 1024)))
    for level in (1, 6, 9):
        comp, t = bench_compress(data, level)
        _, td = bench_decompress(comp)
        print("level %d: compress %d MiB/s (%d -> %d bytes), decompress %d MiB/s" % (
            level,
            size / t / (1024 * 1024),
            len(data),
            len(comp),
            len(comp) / td / (1024 * 1024),
        ))
    return 0


if __name__ == "__main__":
    sys.exit(main())
