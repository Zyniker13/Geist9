# Vendored zstd reference sources

- Release: zstd v1.5.7
- Repository: https://github.com/facebook/zstd
- Commit: `f8745da6ff1ad1e7bab384bd1f9d742439278e99` (the v1.5.7 tag)
- Retrieved: 2026-12-27
- License: BSD-3-Clause (the `LICENSE` file; zstd is dual-licensed BSD-3-Clause
  and GPLv2, and this repository uses it under BSD-3-Clause). The `COPYING`
  file is the GPLv2 option, kept for completeness.

## What is here

- `lib/` and `programs/`: the zstd C sources, used only to build the reference
  `zstd` command-line tool and the `decodecorpus` test tool with
  `scripts/build-reference.sh`. They are never part of a product; the Swift
  library has no C code and no dependency on them.
- `tests/golden-decompression/`, `tests/golden-decompression-errors/`,
  `tests/golden-compression/`, `tests/golden-dictionaries/`: the reference
  test files, used as conformance oracles.
- `tests/decodecorpus.c`, `tests/datagen.c`, `tests/datagen.h`: the corpus
  generator and its data generator, used by `scripts/make-corpus.sh`.

## Checksums

- `LICENSE`: sha256
  `7055266497633c9025b777c78eb7235af13922117480ed5c674677adc381c9d8`
- `COPYING`: sha256
  `f9c375a1be4a41f7b70301dd83c91cb89e41567478859b77eef375a52d782505`
