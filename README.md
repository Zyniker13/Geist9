# swift-deflate

DEFLATE compression for Swift with no dependencies: raw DEFLATE (RFC 1951), zlib (RFC 1950) and gzip (RFC 1952) streams, one-shot and streaming, with limits that stop decompression bombs. Every stream it writes decodes with zlib, and every stream zlib writes decodes with it. Works on macOS, iOS, and Linux.

Status: early development. See `ROADMAP.md` and `STATUS.md`. License: MIT.
