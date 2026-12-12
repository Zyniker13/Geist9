# Performance

Benchmark of compress and decompress throughput on 50 MiB of generated mixed
data, at levels 1, 6, and 9, next to the same run of Python's zlib.

The data recipe (identical in both scripts, verified byte-for-byte by hash):
- first third: the 44-byte string "The quick brown fox jumps over the lazy dog. " repeated
- second third: words drawn from a fixed vocabulary of 300 English words,
  picked by xorshift32 with seed 0x5EED (word index = state % 300), so
  repeats are long, overlapping, and at many distances
- last third: xorshift32 with seed 0x5EED, 4 bytes per round, big-endian

Both compress and decompress are reported in **uncompressed MiB/s** (both
divide by the uncompressed size), so the two columns measure the same thing
and the two scripts are directly comparable.

Run the benchmark:

- Swift (release mode): `BENCH_FULL=1 swift test -c release --filter BenchmarkTests`
  (quick 1 MiB mode: `BENCH_QUICK=1`). `scripts/check.sh` runs the quick mode.
- Python's zlib: `python3 scripts/bench-zlib.py` (quick: `--quick`).

## 50 MiB mixed data, release mode

| Level | swift-deflate compress | swift-deflate decompress | zlib compress | zlib decompress |
|-------|------------------------|--------------------------|---------------|-----------------|
| 1     | 42.7 MiB/s             | 30.9 MiB/s               | 168 MiB/s     | 2839 MiB/s      |
| 6     | 33.6 MiB/s             | 31.9 MiB/s               | 66 MiB/s      | 2783 MiB/s      |
| 9     | 33.1 MiB/s             | 31.7 MiB/s               | 63 MiB/s      | 2661 MiB/s      |

Compressed sizes (zlib wrapper) versus zlib's:

| Level | swift-deflate | zlib | gap |
|-------|---------------|------|-----|
| 1     | 25,487,266    | 25,167,296 | +1.27% |
| 6     | 25,450,981    | 24,538,012 | +3.72% |
| 9     | 25,446,476    | 24,534,092 | +3.72% |

## Per-stage microbenchmark (M8 step 1, 50 MiB, release mode)

Stage timings on the 50 MiB benchmark data, before any M8 optimization. Each
stage reports its own throughput in MiB/s of the work it did.

| Stage | Throughput | Notes |
|-------|-----------|-------|
| Match finder level 1 | 161.1 MiB/s of input | 21.3 M tokens (17.4 M literals, 3.8 M matches), 0.31 s |
| Match finder level 6 | 45.0 MiB/s of input | 21.0 M tokens, 1.11 s |
| Match finder level 9 | 43.0 MiB/s of input | 21.0 M tokens, 1.16 s |
| Adler-32 alone | 3535.8 MiB/s | 0.01 s |
| CRC-32 alone | 600.0 MiB/s | 0.08 s |
| Copy matches alone | 1168.6 MiB/s of output | 35.0 M bytes copied from tokens |
| Plain append alone | 2155.1 MiB/s | 50 MiB append |

Reading: the match finder at levels 6 and 9 (~45 MiB/s) and the decode loop
are the bottlenecks. Checksums and the memory copies are not. The Huffman
decode stage needs the stream's own dynamic tables to measure (a fixed-table
decode of a dynamic block is invalid), so its number is added once step 2
rewrites the decode loop.

## Per-level matcher parameters

The matcher follows zlib's design. Levels 1 to 3 are greedy: they take the
first match that is good enough and insert fewer positions. Levels 4 to 9 use
lazy matching: they look one position ahead and emit a literal if the next
match is longer. The chain length and the nice-match cutoff grow by level.

| Level | max chain | nice match | lazy matching |
|-------|-----------|------------|---------------|
| 0     | 4         | 16         | no            |
| 1     | 8         | 16         | no            |
| 2     | 16        | 32         | no            |
| 3     | 32        | 32         | no            |
| 4     | 64        | 64         | yes           |
| 5     | 64        | 64         | yes           |
| 6     | 128       | 128        | yes           |
| 7     | 256       | 128        | yes           |
| 8     | 512       | 258        | yes           |
| 9     | 1024      | 258        | yes           |

- `max chain`: the hash chain length walked at each position.
- `nice match`: the match length at which the chain search stops early.
- `lazy matching`: whether to look one position ahead and defer a match when
  the next position has a longer one.

## Notes

- swift-deflate is a pure-Swift, dependency-free implementation; zlib is
  heavily optimized C. The throughput gap is expected and is the trade for
  portability (identical output on every platform, no C code, no libz).
- On this data the level now changes both the size and the work: the word
  part has long, overlapping repeats at many distances, so higher levels find
  better matches and the output shrinks from level 1 to 6 to 9.
- Honest gaps against the 0.2.0 targets (M7): decompression is about 1/90 of
  zlib's throughput (target: at least 1/15), and level-1 compression is about
  1/4 of zlib's level 1 (target: at least 1/3). Compressed size at levels 6
  and 9 is about 3.7% larger than zlib's (target: within 3%). These are the
  gaps M7 closes.
- Numbers are from a single run on macOS arm64 (Apple Silicon), Swift 5.10+,
  release build. Throughput varies by machine; rerun the scripts to compare
  on your own hardware.
