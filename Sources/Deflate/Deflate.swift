import Foundation

/// The stream wrapper to read or write.
public enum Wrapper: String, CaseIterable, Sendable {
    /// Raw DEFLATE (RFC 1951), no wrapper.
    case raw
    /// zlib wrapper (RFC 1950): 2-byte header, DEFLATE, Adler-32.
    case zlib
    /// gzip wrapper (RFC 1952): header, DEFLATE, CRC-32, ISIZE.
    case gzip
}

/// One-shot and streaming DEFLATE compression and decompression.
public enum Deflate {

    /// Decompress a complete stream into its original bytes.
    ///
    /// - Parameters:
    ///   - data: The compressed stream.
    ///   - wrapper: The wrapper the stream uses.
    /// - Returns: The decompressed bytes.
    /// - Throws: `DeflateError` if the stream is malformed or a limit is exceeded.
    public static func inflate(_ data: [UInt8], wrapper: Wrapper) throws -> [UInt8] {
        switch wrapper {
        case .raw:
            return try Inflate.decode(data)
        case .zlib:
            return try Wrappers.zlib(data)
        case .gzip:
            return try Wrappers.gzip(data)
        }
    }

    /// Create a streaming decompressor for the given wrapper.
    ///
    /// - Parameters:
    ///   - wrapper: The wrapper the stream uses.
    ///   - maxOutput: Maximum output bytes before an error is thrown.
    ///   - maxRatio: Maximum expansion ratio (output/input) before an error.
    ///     A value of 0 means no ratio limit.
    /// - Returns: A new `StreamingInflate` ready to accept input.
    public static func streamingInflate(
        wrapper: Wrapper,
        maxOutput: Int? = nil,
        maxRatio: Double = 0
    ) -> StreamingInflate {
        return StreamingInflate(wrapper: wrapper, maxOutput: maxOutput, maxRatio: maxRatio)
    }

    /// Create a streaming compressor for the given level and wrapper.
    ///
    /// - Parameters:
    ///   - level: Compression level, 0 (stored) through 9 (best).
    ///   - wrapper: The wrapper to write.
    /// - Returns: A new `StreamingDeflate` ready to accept input.
    public static func streamingDeflate(level: Int, wrapper: Wrapper) -> StreamingDeflate {
        return StreamingDeflate(level: level, wrapper: wrapper)
    }

    /// Compress bytes into a complete stream.
    ///
    /// This is a single feed of the streaming encoder, so the one-shot and
    /// streaming paths share one code path and cannot drift.
    ///
    /// - Parameters:
    ///   - data: The bytes to compress.
    ///   - level: Compression level, 0 (stored) through 9 (best).
    ///   - wrapper: The wrapper to write.
    /// - Returns: The compressed stream.
    /// - Throws: `DeflateError` if the level is out of range.
    public static func deflate(_ data: [UInt8], level: Int, wrapper: Wrapper) throws -> [UInt8] {
        guard (0...9).contains(level) else {
            throw DeflateError.malformed("level \(level) out of range 0...9")
        }
        let stream = StreamingDeflate(level: level, wrapper: wrapper)
        try stream.feed(data)
        try stream.finish()
        return stream.drain()
    }
}

extension Deflate {
    /// `Data` overloads.
    public static func inflate(_ data: Data, wrapper: Wrapper) throws -> Data {
        try Data(inflate([UInt8](data), wrapper: wrapper))
    }

    public static func deflate(_ data: Data, level: Int, wrapper: Wrapper) throws -> Data {
        try Data(deflate([UInt8](data), level: level, wrapper: wrapper))
    }
}
