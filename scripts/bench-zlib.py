#!/usr/bin/env python3
"""Benchmark Python's zlib on the same mixed data the Swift benchmark uses.

Data recipe (must match Tests/DeflateTests/BenchmarkTests.swift exactly):
  - 50 MiB total (50 * 1024 * 1024 bytes)
  - first third: the 44-byte string "The quick brown fox jumps over the lazy dog. " repeated
  - second third: words drawn from a fixed vocabulary of 300 English words,
    picked by xorshift32 with seed 0x5EED (word index = state % 300), so
    repeats are long, overlapping, and at many distances
  - last third: xorshift32 with seed 0x5EED, 4 bytes per round, big-endian

Usage:
  python3 scripts/bench-zlib.py            # full 50 MiB
  python3 scripts/bench-zlib.py --quick    # 1 MiB (matches the Swift quick mode)

Prints one line per (level, operation) with the throughput in uncompressed
MiB/s (both compress and decompress divide by the uncompressed size).
"""
import argparse
import sys
import time
import zlib

SEED = 0x5EED
TEXT = b"The quick brown fox jumps over the lazy dog. "

# Fixed vocabulary of 300 common English words, identical to
# Tests/DeflateTests/BenchmarkTests.swift. Order matters: the word index is
# state % len(VOCAB), so both scripts must list the words in the same order.
VOCAB = [
    "the", "be", "to", "of", "and", "a", "in", "that", "have", "it",
    "for", "not", "on", "with", "he", "as", "you", "do", "at", "this",
    "but", "his", "by", "from", "they", "we", "say", "her", "she", "or",
    "an", "will", "my", "one", "all", "would", "there", "their", "what", "so",
    "up", "out", "if", "about", "who", "get", "which", "go", "me", "when",
    "make", "can", "like", "time", "no", "just", "him", "know", "take", "people",
    "into", "year", "your", "good", "some", "could", "them", "see", "other", "than",
    "then", "now", "look", "only", "come", "its", "over", "think", "also", "back",
    "after", "use", "two", "how", "our", "work", "first", "well", "way", "even",
    "new", "want", "because", "any", "these", "give", "day", "most", "us", "man",
    "great", "water", "little", "old", "big", "small", "large", "next", "early", "young",
    "few", "public", "same", "another", "must", "state", "high", "each", "right", "far",
    "night", "life", "world", "house", "school", "family", "friend", "hand", "part", "place",
    "case", "week", "company", "system", "program", "question", "government", "number", "point", "type",
    "line", "end", "member", "air", "car", "money", "story", "fact", "month", "lot",
    "study", "book", "eye", "job", "word", "business", "issue", "side", "kind", "head",
    "black", "white", "red", "blue", "green", "yellow", "brown", "pink", "purple", "orange",
    "gray", "light", "dark", "hot", "cold", "warm", "cool", "fast", "slow", "quick",
    "easy", "hard", "strong", "weak", "tall", "deep", "wide", "narrow", "long", "thick",
    "thin", "heavy", "full", "empty", "open", "close", "start", "stop", "begin", "move",
    "run", "walk", "jump", "fly", "swim", "drive", "ride", "sit", "stand", "lie",
    "sleep", "wake", "eat", "drink", "read", "write", "speak", "talk", "listen", "hear",
    "watch", "feel", "touch", "taste", "smell", "learn", "understand", "remember", "forget", "believe",
    "hope", "wish", "need", "love", "hate", "fear", "enjoy", "prefer", "choose", "decide",
    "plan", "prepare", "build", "create", "design", "fix", "repair", "break", "turn", "push",
    "pull", "lift", "carry", "hold", "keep", "save", "spend", "pay", "buy", "sell",
    "send", "bring", "lead", "follow", "reach", "pass", "cross", "enter", "leave", "arrive",
    "stay", "remain", "change", "grow", "develop", "improve", "increase", "decrease", "share", "divide",
    "count", "measure", "compare", "connect", "separate", "combine", "mix", "sort", "order", "arrange",
    "fill", "cover", "hide", "show", "reveal", "protect", "defend", "attack", "fight", "win",
]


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


def make_words(n):
    """n bytes of words from VOCAB, picked by xorshift32 (seed SEED)."""
    out = bytearray()
    state = SEED
    while len(out) < n:
        state ^= (state << 13) & 0xFFFFFFFF
        state ^= state >> 17
        state ^= (state << 5) & 0xFFFFFFFF
        out += VOCAB[state % len(VOCAB)].encode("ascii")
    return bytes(out[:n])


def make_data(size):
    p1 = size // 3
    p2 = size // 3
    p3 = size - p1 - p2
    text = (TEXT * (p1 // len(TEXT) + 1))[:p1]
    return text + make_words(p2) + xorshift32(SEED, p3)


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
            len(data) / td / (1024 * 1024),
        ))
    return 0


if __name__ == "__main__":
    sys.exit(main())
