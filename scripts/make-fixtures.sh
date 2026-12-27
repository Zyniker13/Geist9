#!/usr/bin/env bash
# Generate the fixture set: compress a committed set of inputs with the
# reference tool at every required level and option, and commit the results
# with a manifest.json.
#
# Usage: scripts/make-fixtures.sh
# Run from the repository root. Builds the reference tools if needed.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="Tests/ZstdTests/Fixtures"
IN="$OUT/inputs"
mkdir -p "$IN"

if [ ! -x .build/reference/zstd ]; then
    scripts/build-reference.sh >/dev/null
fi
ZSTD=.build/reference/zstd

# --- Inputs: empty, one byte, all-zero, repetitive, random, binary, text,
# --- and sizes around the 128 KiB block boundary.
: > "$IN/empty"
printf 'A' > "$IN/one-byte"
dd if=/dev/zero of="$IN/all-zero" bs=1024 count=200 2>/dev/null
printf 'abcdefghij' > "$IN/repetitive"
for i in $(seq 1 500); do cat "$IN/repetitive"; done > "$IN/repetitive.tmp" && mv "$IN/repetitive.tmp" "$IN/repetitive"
head -c 100000 /dev/urandom > "$IN/random"
head -c 65536 /dev/urandom > "$IN/binary"
printf 'The quick brown fox jumps over the lazy dog. ' > "$IN/text"
for i in $(seq 1 200); do cat "$IN/text"; done > "$IN/text.tmp" && mv "$IN/text.tmp" "$IN/text"
# Sizes around the 128 KiB block boundary (text so they compress).
for size in 131071 131072 131073; do
    head -c "$size" "$IN/text" > "$IN/text-$size" 2>/dev/null || \
        for i in $(seq 1 50); do head -c 4096 "$IN/text" | dd bs=1 count=4096 2>/dev/null; done | head -c "$size" > "$IN/text-$size"
done

# --- Train a dictionary from the text and repetitive inputs.
"$ZSTD" --train -q -r 1 "$IN/text" "$IN/repetitive" "$IN/text-131072" -o "$IN/dict" 2>/dev/null || true

# --- Clean previous fixtures (keep the inputs).
find "$OUT" -maxdepth 1 -name "*.zst" -delete 2>/dev/null || true
rm -f "$OUT/manifest.json"

# --- Compress every input at levels 1, 3, 9, 19.
for input in "$IN"/*; do
    [ -f "$input" ] || continue
    base=$(basename "$input")
    [ "$base" = "dict" ] && continue
    for level in 1 3 9 19; do
        "$ZSTD" -q -f "-$level" -o "$OUT/${base}.L${level}.zst" "$input"
    done
done

# --- Extra options on the text and repetitive inputs at level 3.
for base in text repetitive; do
    "$ZSTD" -q -f -3 --long -o "$OUT/${base}.L3.long.zst" "$IN/$base"
    "$ZSTD" -q -f -3 -C -o "$OUT/${base}.L3.checksum.zst" "$IN/$base"       # checksum on
    "$ZSTD" -q -f -3 --no-content-size -o "$OUT/${base}.L3.no-csize.zst" "$IN/$base"
done

# --- With a trained dictionary.
if [ -f "$IN/dict" ]; then
    for base in text repetitive; do
        "$ZSTD" -q -f -3 -D "$IN/dict" -o "$OUT/${base}.L3.dict.zst" "$IN/$base"
    done
fi

# --- As several frames: compress each half of the text as its own frame.
head -c 5000 "$IN/text" > "$IN/text-half1"
head -c 5000 "$IN/text" > "$IN/text-half2"
"$ZSTD" -q -f -3 -o "$OUT/text-half1.zst" "$IN/text-half1"
"$ZSTD" -q -f -3 -o "$OUT/text-half2.zst" "$IN/text-half2"
cat "$OUT/text-half1.zst" "$OUT/text-half2.zst" > "$OUT/text.multi.zst"
rm "$IN/text-half1" "$IN/text-half2" "$OUT/text-half1.zst" "$OUT/text-half2.zst"

# --- With a skippable frame between frames: build one manually.
# Skippable frame: magic 0x184D2A50 (little-endian u32), size (4 bytes LE),
# payload. The frame carries a compressed frame after it.
python3 - "$OUT/text-skip.zst" "$IN/text" <<'EOF'
import struct, sys, subprocess
out_path, input_path = sys.argv[1], sys.argv[2]
# Compress the data as one frame with the reference tool.
comp = subprocess.run([".build/reference/zstd", "-q", "-f", "-3", "-c", input_path], capture_output=True).stdout
payload = b"swift-zstd fixture skippable frame"
header = struct.pack("<II", 0x184D2A50, len(payload))
with open(out_path, "wb") as f:
    f.write(header + payload + comp)
EOF

# --- Write the manifest: every fixture with its input, options, and the
# --- reference tool's decoded size.
python3 - "$OUT" <<'EOF'
import json, os, subprocess, sys
out = sys.argv[1]
manifest = []
for name in sorted(os.listdir(out)):
    if not name.endswith(".zst"):
        continue
    path = os.path.join(out, name)
    # Find the input: strip the option suffixes.
    base = name[:-4]
    for suffix in (".L19", ".L9", ".L3", ".L1"):
        if base.endswith(suffix):
            base = base[: -len(suffix)]
            break
    input_path = os.path.join(out, "inputs", base)
    entry = {"fixture": name}
    if os.path.exists(input_path):
        entry["input"] = os.path.relpath(input_path, os.path.dirname(out))
        with open(input_path, "rb") as f:
            entry["inputSize"] = len(f.read())
    entry["size"] = os.path.getsize(path)
    manifest.append(entry)
with open(os.path.join(out, "manifest.json"), "w") as f:
    json.dump(manifest, f, indent=2)
    f.write("\n")
print(f"wrote {len(manifest)} fixture entries")
EOF

echo "fixtures in $OUT"
