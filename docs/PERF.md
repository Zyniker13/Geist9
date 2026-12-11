# Performance

Benchmark of compress and decompress throughput on 50 MiB of generated mixed
data (first half repeated English text, second half xorshift32 random bytes,
seed 0x5EED), at levels 1, 6, and 9, next to the same run of Python's zlib.

Run the benchmark:

- Swift (release mode): `BENCH_FULL=1 swift test -c release --filter BenchmarkTests`
  (quick 1 MiB mode: `BENCH_QUICK=1`). `scripts/check.sh` runs the quick mode.
- Python's zlib: `python3 scripts/bench-zlib.py` (quick: `--quick`).

The two scripts use the identical data recipe, so the numbers are comparable.

## 50 MiB mixed data, release mode

| Level | swift-deflate compress | swift-deflate decompress | zlib compress | zlib decompress |
|-------|------------------------|--------------------------|---------------|-----------------|
| 1     | 33.8 MiB/s             | 7.6 MiB/s                | 101 MiB/s     | 2351 MiB/s      |
| 6     | 34.3 MiB/s             | 7.7 MiB/s                | 87 MiB/s      | 3423 MiB/s      |
| 9     | 32.2 MiB/s             | 8.2 MiB/s                | 80 MiB/s      | 1972 MiB/s      |

Compressed sizes (zlib wrapper) are within ~0.4% of zlib's:

| Level | swift-deflate | zlib |
|-------|---------------|------|
| 1     | 26,398,244    | 26,376,140 |
| 6     | 26,398,244    | 26,299,948 |
| 9     | 26,398,244    | 26,299,948 |

## Notes

- swift-deflate is a pure-Swift, dependency-free implementation; zlib is
  heavily optimized C. The throughput gap is expected and is the trade for
  portability (identical output on every platform, no C code, no libz).
- Compressed size is within ~0.4% of zlib at every level on this data.
- On this data the level does not change the output or the work: the text
  half is a 44-byte period, which is fully matched at every level, and the
  random half has no 3-byte hash collisions, so the hash chains are empty.
  A data set with longer, overlapping repeats would show the level's effect
  on both ratio and speed.
- Numbers are from a single run on macOS arm64 (Apple Silicon), Swift 5.10+,
  release build. Throughput varies by machine; rerun the scripts to compare
  on your own hardware.
