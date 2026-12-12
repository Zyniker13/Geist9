# swift-deflate

DEFLATE compression for Swift with no dependencies: raw DEFLATE (RFC 1951),
zlib (RFC 1950) and gzip (RFC 1952) streams, one-shot and streaming, with
limits that stop decompression bombs. Every stream it writes decodes with
zlib, and every stream zlib writes decodes with it. Works on macOS, iOS, and
Linux.

License: MIT.

## Requirements

- Swift 5.10+
- macOS 13+, iOS 16+, or Linux

## Installation

Add the package to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/Zyniker13/Geist9.git", from: "0.1.0"),
],
targets: [
    .target(name: "MyTarget", dependencies: [
        .product(name: "Deflate", package: "Geist9"),
    ]),
]
```

Then `import Deflate`.

## API

The public surface is one enum, `Deflate`, plus a `Wrapper` enum and a
streaming compressor and decompressor.

```swift
public enum Wrapper: String, CaseIterable, Sendable {
    case raw     // raw DEFLATE (RFC 1951)
    case zlib    // zlib wrapper (RFC 1950)
    case gzip    // gzip wrapper (RFC 1952)
}

public enum Deflate {
    static func deflate(_ data: [UInt8], level: Int, wrapper: Wrapper) throws -> [UInt8]
    static func inflate(_ data: [UInt8], wrapper: Wrapper) throws -> [UInt8]
    static func streamingDeflate(level: Int, wrapper: Wrapper) -> StreamingDeflate
    static func streamingInflate(wrapper: Wrapper, maxOutput: Int? = nil, maxRatio: Double = 0) -> StreamingInflate
}
```

`Data` overloads of `deflate` and `inflate` are also provided. `level` is
`0` (stored, no compression) through `9` (best). Malformed input is an error
(`DeflateError`), never a crash or a hang.

### Compress and decompress

```swift
import Deflate

let input = Array("Hello, swift-deflate. ".utf8)

// Compress to a zlib stream at level 6.
let compressed = try Deflate.deflate(input, level: 6, wrapper: .zlib)

// Decompress it back.
let restored = try Deflate.inflate(compressed, wrapper: .zlib)
assert(restored == input)
```

### Choose the wrapper

```swift
let raw  = try Deflate.deflate(input, level: 6, wrapper: .raw)
let zlib = try Deflate.deflate(input, level: 6, wrapper: .zlib)
let gzip = try Deflate.deflate(input, level: 6, wrapper: .gzip)
```

### Streaming compression

Use `streamingDeflate` when the input arrives in chunks (a file, a socket, a
`Data` read incrementally). The level and wrapper are fixed at creation. Feed
chunks, drain the compressed bytes as they are produced, and call `finish`
when the input is exhausted.

Fed with no `flush`, the output is byte-identical to the one-shot
`Deflate.deflate` on the same input, because both run the same encoder. A
`flush` ends the current block and writes an empty stored block, so everything
fed so far can be decoded at once while the stream stays open for more input.

```swift
var out: [UInt8] = []
let stream = Deflate.streamingDeflate(level: 6, wrapper: .zlib)
for chunk in chunks {
    try stream.feed(chunk)
    out += stream.drain()
}
try stream.finish()
out += stream.drain()
```

### Streaming decompression

Use `streamingInflate` when the input arrives in chunks (a file, a socket, a
`Data` read incrementally). Feed chunks, drain the output after each feed,
and check `isComplete` when the input is exhausted.

```swift
var out: [UInt8] = []
let stream = Deflate.streamingInflate(wrapper: .zlib)
for chunk in chunks {
    try stream.feed(chunk)
    out += stream.drain()
}
guard stream.isComplete else { throw DeflateError.malformed("incomplete stream") }
```

### Limits against decompression bombs

`streamingInflate` takes optional limits. `maxOutput` caps the number of
output bytes; `maxRatio` caps the expansion ratio (output divided by input),
where `0` means no ratio limit. Exceeding a limit throws.

```swift
let stream = Deflate.streamingInflate(wrapper: .zlib, maxOutput: 10_000_000, maxRatio: 100)
```

## Performance

See `docs/PERF.md` for throughput next to Python's `zlib`. swift-deflate is
a pure-Swift implementation with no C code and no `libz`; it trades some
throughput for portability and a small, auditable code base.

## Status

See `ROADMAP.md` and `STATUS.md`.
