# Streaming encoder design (M7 step 4)

## Context

M7 step 4 adds `StreamingDeflate` (level and wrapper set at creation; `feed`,
`flush`, `finish`, `drain`, with `Data` overloads). `flush()` must end the
current block and write an empty stored block (`00 00 FF FF`) so everything fed
so far decodes at once. The one-shot `Deflate.deflate` must become a single feed
of the streaming encoder so the two cannot drift.

The done-when bar is strict: for every fixture input and 1,000 seeded inputs, at
every level and wrapper, `StreamingDeflate` fed in chunks of every size from 1 to
64 with no flush must give **exactly** the bytes of the one-shot call.

## Decision

The streaming encoder buffers all fed input and runs the **same** one-shot
encoding on it. Concretely:

- `feed` appends to a pending buffer and updates the wrapper checksum
  (Adler-32 or CRC-32) incrementally.
- `flush` encodes the pending buffer with the one-shot encoder but with the
  final block marked non-final (`bfinal = 0`), then emits an empty stored block
  (`bfinal = 0`, `btype = 00`, `LEN = 0`, `NLEN = 0xFFFF`) into the **same**
  `BitWriter`, so its `alignToByte()` pads the zero bits of a mid-byte
  compressed block and the 3 header bits land in that padding. After a stored
  block (level 0) the marker is exactly `00 00 FF FF`; after a compressed block
  (levels 1-9) the 3 header bits share the last byte with the block's tail.
  The buffer is then cleared.
- `finish` encodes the remaining pending buffer with the final block marked
  final (`bfinal = 1`); if the buffer is empty it emits a final empty block
  (stored at level 0, Huffman at levels 1-9). Then it appends the wrapper
  trailer and marks complete.
- The wrapper header is written once, on the first `feed` (or `flush`/`finish`),
  so an empty stream still gets a valid header.

Because the no-flush path runs the identical `LZ77.match` + `CompressedBlocks`
+ wrapper code on the identical byte sequence, the output is byte-identical to
the one-shot call by construction. The one-shot `Deflate.deflate` is rewritten as
a single `feed` of the whole input followed by `finish`, so the two share one
code path and cannot drift.

To make the final-block flag a parameter, `CompressedBlocks.encode` and
`DeflateEncoder.encode` take a `finalBlock: Bool` (default `true`), and the
stored-block path takes it too. The default keeps the existing one-shot call
sites unchanged. To emit the empty stored block into the same `BitWriter` as
the preceding block, `CompressedBlocks.encodeInto(w:finalBlock:)` and
`DeflateEncoder.encodeInto(w:finalBlock:)` / `encodeStoredInto(w:finalBlock:)`
write into a caller-supplied writer instead of creating a fresh one.

## Consequences

- Byte-identity of the no-flush path is guaranteed, not tested into existence.
- A `flush` mid-stream changes the block structure (the flushed prefix is
  matched as a standalone stream), so flushed output is generally larger than
  the no-flush output. That is expected and matches zlib's `Z_SYNC_FLUSH`.
- The one-shot and streaming paths share `DeflateEncoder`, so a future encoder
  change applies to both.
