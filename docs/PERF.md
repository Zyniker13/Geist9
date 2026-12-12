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

Measured on an otherwise-idle macOS arm64 machine (load ~1.5), one run each,
release build, after the M8 step-2 decode work. The earlier contended-machine
numbers are kept below for reference.

| Level | swift-deflate compress | swift-deflate decompress | zlib compress | zlib decompress |
|-------|------------------------|--------------------------|---------------|-----------------|
| 1     | 65.4 MiB/s             | 207.2 MiB/s              | 167 MiB/s     | 2811 MiB/s      |
| 6     | 31.8 MiB/s             | 223.1 MiB/s              | 67 MiB/s      | 2762 MiB/s      |
| 9     | 31.1 MiB/s             | 229.8 MiB/s              | 64 MiB/s      | 2772 MiB/s      |

The M8 gates, measured against these numbers:
- Decompression at level 1: 207.2 MiB/s against the 187.4 MiB/s bar
  (1/15 of zlib's 2811). Met, with a +10.5% margin.
- Level-1 compression: 65.4 MiB/s against the 55.7 MiB/s bar (1/3 of zlib's
  167). Met.
- Levels 6 and 9 sizes: see the size table below.

Compressed sizes (zlib wrapper) versus zlib's:

| Level | swift-deflate | zlib | gap |
|-------|---------------|------|-----|
| 1     | 25,487,266    | 25,167,296 | +1.27% |
| 6     | 25,034,859    | 24,538,012 | +2.02% |
| 9     | 25,032,158    | 24,534,092 | +2.03% |

Levels 6 and 9 are within 3% of zlib's size at the same level, and both are
smaller than level 1 (25,487,266). The size gate is met.

Earlier contended-machine numbers (load 3.8, superseded by the table above):
level 1 compress 42.7 / decompress 30.9; level 6 33.6 / 31.9; level 9 33.1 /
31.7 MiB/s. Those were taken while other work ran on the machine and understated
throughput; the current table is the honest one.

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

### M8 step 2 and 3 results

After the step-2 decode work and the step-3 CRC-32 slicing-by-8:
- Decode alone: 216.7 MiB/s (level-1 raw stream).
- End-to-end inflate (zlib): 199.1 MiB/s; the end-to-end benchmark reports
  level-1 decompress at 213.8 MiB/s and level-1 compress at 68.9 MiB/s.
- CRC-32 alone: 2471.7 MiB/s (up from 600.0), same checksum value.
- Adler-32 alone: unchanged at ~3560 MiB/s (already deferred-modulo).

### M8 step 4: the match finder, measured

The step-4 plan was to compare matches eight bytes at a time and reuse the
`head`/`prev` arrays. Measurement says neither helps on this data:
- An eight-byte match comparison (load 8 bytes, XOR, find the first
  differing byte) made the match finder *slower*: level 1 fell from 161 to
  132 MiB/s and level 6 from 45 to 39. The matches on this data are short
  (mostly 3 to 10 bytes), so the 8-byte load and the trailing-zero count
  cost more than they save. The change was reverted; the byte-at-a-time
  compare stays.
- The `head`/`prev` arrays are 256 KB + 32 KB allocated once per `match`
  call, i.e. once per encode, against 50 MiB of matching work. The
  allocation is not a bottleneck.

The match finder is therefore left as it is. Level-1 compression already
runs at 68.9 MiB/s against the 55.7 MiB/s gate, and the levels 6 and 9
sizes are within 3% of zlib's, so no gate depends on it.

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
