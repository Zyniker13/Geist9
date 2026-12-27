#!/usr/bin/env bash
# Generate the seeded corpus of zstd frames with the reference decodecorpus
# tool, and commit them. The corpus is at least 2,000 frames, with and without
# dictionaries, so the decoder can be tested against every feature RFC 8878
# defines.
#
# Usage: scripts/make-corpus.sh
# Run from the repository root. Builds the reference tools if needed, then
# generates the corpus into Tests/Conformance/corpus/.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="Tests/Conformance/corpus"
mkdir -p "$OUT"

# Build the reference tools if they are not there.
if [ ! -x .build/reference/decodecorpus ]; then
    scripts/build-reference.sh >/dev/null
fi

DC=.build/reference/decodecorpus
ZSTD=.build/reference/zstd

# Generate 2,000 frames without a dictionary, in four seed batches so a
# re-run is reproducible. The output directory must exist before decodecorpus
# writes into it.
rm -f "$OUT"/*.zst "$OUT"/*.bin
for seed in 1 2 3 4; do
    mkdir -p "$OUT/s$seed"
    "$DC" -s"$seed" -n500 -p"$OUT/s$seed" -o"$OUT/s$seed" >/dev/null
done

# Generate 500 frames with a dictionary. The decodecorpus tool generates its
# own random dictionary when given --use-dict=<size>; the size must be at least
# ZDICT_DICTSIZE_MIN + ZDICT_CONTENTSIZE_MIN + 1 (256 + 128 + 1 = 385), and
# the tool writes the dictionary it used to <path>/dictionary.
mkdir -p "$OUT/dict"
DICT="$OUT/dict.bin"
"$DC" -s5 -n500 --use-dict=2000 -p"$OUT/dict" -o"$OUT/dict" >/dev/null
cp "$OUT/dict/dictionary" "$DICT"

# Count the frames.
COUNT=$(find "$OUT" -name '*.zst' | wc -l | tr -d ' ')
echo "generated $COUNT frames in $OUT"

# Verify every frame decodes with the reference tool. The dictionary frames
# decode with the dictionary the tool wrote.
for f in "$OUT"/*.zst "$OUT"/s*/*.zst "$OUT"/dict/*.zst; do
    [ -f "$f" ] || continue
    case "$f" in
        "$OUT"/dict/*.zst)
            "$ZSTD" -t -D "$OUT/dict/dictionary" "$f" >/dev/null 2>&1 || { echo "frame failed: $f" >&2; exit 1; }
            ;;
        *)
            "$ZSTD" -t "$f" >/dev/null 2>&1 || { echo "frame failed: $f" >&2; exit 1; }
            ;;
    esac
done
echo "all frames verified"
