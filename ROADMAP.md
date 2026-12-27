# Roadmap

Goal: `swift-zstd` 0.1.0 is a dependency-free Swift library (5.10+, macOS 13+, iOS 16+, and Linux) that decodes and encodes Zstandard frames exactly as RFC 8878 defines them, with dictionaries, streaming in both directions, with identical results on every platform.

Fixed choices:
- Swift Package Manager only, with one library product, `Zstd`, and an MIT license.
- No dependencies outside the Swift standard library and Foundation: no libzstd, no `Compression` framework, and no C code in the product. XXH64 is in the library, written from its specification.
- The specification is RFC 8878 (Zstandard Compression and the `application/zstd` Media Type), with its errata. Write what you learn in `docs/SPEC.md` in your own words, and cite sections by number. Where the reference implementation does something the RFC leaves open (block size limits in practice, window sizes the reference refuses), record it there with the reference's behavior.
- The reference implementation, zstd, at its latest stable release when M0 starts, taken from its git tag and vendored under `vendor/zstd/` with `SOURCE.md` naming the release, the commit, its checksum, and the license chosen (zstd is dual BSD-3-Clause and GPLv2; use it under BSD-3-Clause). Its C sources are test tooling only: `scripts/build-reference.sh` builds the `zstd` command-line tool and the `decodecorpus` test tool with the runner's C compiler (no setup action) into a scratch folder made by `mktemp -d` or under `.build/`. They are never part of a product.
- Decoding covers everything RFC 8878 defines: frames and skippable frames, raw, RLE, and compressed blocks, literals (raw, RLE, and Huffman, with one or four streams and treeless reuse), sequences with FSE tables (predefined, RLE, compressed, and repeat modes), repeat offsets, the content checksum, window sizes up to the limit you set, and dictionaries (raw content and the RFC's dictionary format). Concatenated frames decode as one stream.
- Encoding: levels 1 to 19 with the reference's meaning for window size and strategy (fast, double fast, greedy, lazy, lazy2, and the optimal parsers described in your own words), the checksum flag, the content size flag, dictionaries, and streaming input with flush and end. The output need not match the reference byte for byte; it must decode with the reference tool to the same bytes.
- `scripts/check.sh` runs exactly what CI runs (`ubuntu-latest` and `macos-latest`, free on public repositories). It runs `swift test` through `scripts/run-bounded.py`. Nothing in the repository names a path outside it.
- Safe by default: a malformed frame is an error with the byte offset and the rule it breaks, never a crash or a hang, and limits on window size, output size, and output-to-input ratio stop hostile frames, each with a test.

Oracles:
- **The reference test files.** The vendored `tests/golden-decompression/`, `tests/golden-decompression-errors/`, `tests/golden-compression/`, and `tests/golden-dictionaries/` of zstd: every good file decodes to what the reference tool gives, and every error file fails with an error for the rule it breaks. Record each in `Tests/Conformance/expected.json`.
- **The corpus generator.** `decodecorpus` makes random valid frames that use every feature, with their decoded content. `scripts/make-corpus.sh` generates a seeded set of at least 2,000 frames (with and without dictionaries) and commits them, or commits the seeds and regenerates them in `check.sh` when that is fast enough. The decoder must read every one.
- **Fixtures made by the reference tool.** `scripts/make-fixtures.sh` compresses a committed set of inputs (text, binary, random, all-zero, repetitive, empty, one byte, and sizes around block boundaries) at levels 1, 3, 9, and 19, with `--long`, with and without the checksum and content size, with a trained dictionary, as several frames, and with skippable frames between them, and commits them with a `manifest.json`.
- **Cross-checks of the encoder.** For every fixture input and level, plus 1,000 seeded random inputs, the library's output is tested with `zstd -t` and decoded with `zstd -d` from `check.sh`, and must give back the input. A test checks that level 3 output is within 5% of the reference tool's size on the text inputs.
- **The specification.** Each part is a test with its section in the name: the frame header and its descriptor, the window descriptor, skippable frames, block headers, literals headers, Huffman tree description and weights, FSE table description, the predefined distributions, sequence execution and repeat offsets, the checksum, and the dictionary format.
- **Malformed frames.** Beyond the reference's error files, a hand-written list in `Tests/Fixtures/bad-frames.json`, each built by a committed script with its exact error: a wrong magic, a reserved bit set, a window past the limit, a block past the maximum size, a Huffman tree whose weights don't sum to a power of two, an FSE table with too many symbols, an offset past the window or dictionary, a sequence that writes past the block, a checksum mismatch, a dictionary ID that doesn't match, and truncation at every stage.
- **Fuzzing.** 100,000 mutated frames (seeded) never crash or hang, and every round trip of seeded random input gives back the input; record the run in `docs/FUZZ.md`.

Cases expected to fail for now are listed in `Tests/Conformance/expected-failures.txt`, one file and reason per line, and are never skipped silently. The harness fails on any failing case the list doesn't name, and on any listed case that passes, so the list only ever shrinks.

## M0: Skeleton, data, and CI
Package `Zstd`, `scripts/check.sh` (with `scripts/run-bounded.py`), `scripts/build-reference.sh`, `.github/workflows/ci.yml` (actions pinned to SHAs, `contents: read`), the vendored reference sources and test files with `SOURCE.md`, `expected.json`, the corpus and fixture scripts with their committed output, and a harness that prints the pass count. Every case fails at first, so list them all.
Done when: `scripts/check.sh` passes locally and on CI, and `STATUS.md` records the starting pass counts.

## M1: Frames, blocks, and raw content
Frame headers, skippable frames, block headers, raw and RLE blocks, raw and RLE literals, the content checksum with XXH64, and concatenated frames.
Done when: section-named unit tests cover each rule, and every reference file and corpus frame that uses only these parts decodes.

## M2: Entropy decoding
Huffman literals (one and four streams, treeless reuse), FSE sequence tables in all four modes, sequence execution, repeat offsets, and dictionaries.
Done when: every good reference file, corpus frame, and fixture decodes one-shot to its content, every error file and every entry in `bad-frames.json` gives its error, and `expected-failures.txt` is empty.

## M3: Streaming decoder and limits
Done when: streaming equals one-shot for every reference file, corpus frame, and fixture at every chunk size from 1 to 64, a release-mode executable run from `check.sh` decodes a generated 1 GB stream with peak memory (from `getrusage`, bytes on macOS and KiB on Linux) under the window size plus 16 MiB over its baseline, and each limit stops a hostile frame with its error.

## M4: Encoder
Block splitting, literal and sequence encoding with Huffman and FSE table building (choosing predefined, RLE, compressed, or repeat modes by cost), the match finders for each strategy, levels 1 to 19, dictionaries, and streaming input with flush and end.
Done when: every encoder cross-check case passes `zstd -t` and decodes to its input, the size check holds, and streaming and one-shot output decode to the same bytes for every fixture input at chunk sizes 1, 7, 64, and 65,536.

## M5: Fuzzing and performance
Done when: the fuzz run is recorded with zero crashes and hangs, `docs/PERF.md` records release-mode numbers against the built reference tool on the same machine, decoding runs at no less than a quarter of its speed and level 3 encoding at no less than a fifth, and decode time grows no more than 2.2 times when the input doubles.

## M6: Documentation and 0.1.0
README API guide (one-shot and streaming, decoding and encoding, levels, dictionaries, checksums, limits, errors, and pairing with a tar library for `.tar.zst`) with every example run by a test, and `CHANGELOG.md`.
Done when: the tag is pushed on a commit whose CI is green on both platforms, and `expected-failures.txt` is still empty. Then list "Move to BITS-Freeware" under Needs the Maintainer.
