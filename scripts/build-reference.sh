#!/usr/bin/env bash
# Build the reference zstd tool and the decodecorpus test tool from the
# vendored C sources, with the runner's C compiler. The binaries go into a
# scratch folder made by mktemp -d or under .build/; nothing is written
# outside the repository. The tools are test tooling only and are never part
# of a product.
#
# Usage: scripts/build-reference.sh [output-dir]
#   With no argument, builds into .build/reference/.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="${1:-$(pwd)/.build/reference}"
mkdir -p "$OUT"

VENDOR="$(pwd)/vendor/zstd"
NCPU="$(sysctl -n hw.ncpu 2>/dev/null || nproc)"

# Build the zstd command-line tool. ZSTD_NO_ASM=1 so the build does not
# depend on an assembler (the runners may lack one for the .S files).
make -C "$VENDOR/programs" -j"$NCPU" ZSTD_NO_ASM=1 zstd >/dev/null

# Build the decodecorpus test tool. decodecorpus.c includes the library's
# zstd_compress.c directly, so the library sources must NOT also be compiled
# and linked, or every symbol is duplicated. But decodecorpus.c also calls
# ZSTD_updateTree, which lives in zstd_opt.c and is not included, so
# zstd_opt.c is compiled and linked alongside. The asm decompressor is
# disabled (ZSTD_DISABLE_ASM) so the build does not depend on an assembler.
# Build it directly with the compiler.
CC="${CC:-cc}"
"$CC" -O2 -DZDICT_STATIC_LINKING_ONLY -DZSTD_DISABLE_ASM \
    -I"$VENDOR/lib" -I"$VENDOR/lib/common" -I"$VENDOR/lib/compress" \
    -I"$VENDOR/lib/decompress" -I"$VENDOR/lib/legacy" -I"$VENDOR/lib/dictBuilder" \
    -I"$VENDOR/lib/deprecated" -I"$VENDOR/programs" -I"$VENDOR/tests" \
    -o "$OUT/decodecorpus" \
    "$VENDOR/tests/decodecorpus.c" \
    "$VENDOR/tests/datagen.c" \
    "$VENDOR/tests/util.c" \
    "$VENDOR/tests/timefn.c" \
    "$VENDOR/tests/lorem.c" \
    "$VENDOR/tests/benchfn.c" \
    "$VENDOR/lib/compress/zstd_opt.c" \
    "$VENDOR/lib/compress/zstd_preSplit.c" \
    "$VENDOR/lib/compress/hist.c" \
    "$VENDOR/lib/compress/zstd_compress_sequences.c" \
    "$VENDOR/lib/compress/zstd_lazy.c" \
    "$VENDOR/lib/compress/zstd_ldm.c" \
    "$VENDOR/lib/decompress/zstd_decompress.c" \
    "$VENDOR/lib/decompress/zstd_ddict.c" \
    "$VENDOR/lib/decompress/zstd_decompress_block.c" \
    "$VENDOR/lib/decompress/huf_decompress.c" \
    "$VENDOR/lib/compress/zstd_double_fast.c" \
    "$VENDOR/lib/compress/zstd_fast.c" \
    "$VENDOR/lib/compress/zstd_compress_literals.c" \
    "$VENDOR/lib/compress/fse_compress.c" \
    "$VENDOR/lib/compress/huf_compress.c" \
    "$VENDOR/lib/dictBuilder/zdict.c" \
    "$VENDOR/lib/dictBuilder/fastcover.c" \
    "$VENDOR/lib/dictBuilder/divsufsort.c" \
    "$VENDOR/lib/dictBuilder/cover.c" \
    "$VENDOR/lib/common/error_private.c" \
    "$VENDOR/lib/common/pool.c" \
    "$VENDOR/lib/common/entropy_common.c" \
    "$VENDOR/lib/common/fse_decompress.c" \
    "$VENDOR/lib/common/zstd_common.c" \
    "$VENDOR/lib/compress/zstd_compress_superblock.c" \
    "$VENDOR/lib/common/xxhash.c" \
    -lm >/dev/null

# Copy the zstd binary into the output folder.
cp "$VENDOR/programs/zstd" "$OUT/zstd"

echo "built reference tools in $OUT"
"$OUT/zstd" --version
