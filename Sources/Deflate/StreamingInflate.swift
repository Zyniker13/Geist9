import Foundation

/// A streaming DEFLATE decompressor that accepts input in chunks of any size
/// and handles the zlib (RFC 1950) and gzip (RFC 1952) wrappers.
///
/// Keeps only the 32 KB window it needs (RFC 1951 section 3.2.5), so memory
/// use for back-reference resolution is bounded regardless of output size.
/// Reports how many input bytes it used.
///
/// Usage:
///     let s = try Deflate.streamingInflate(wrapper: .zlib)
///     for chunk in chunks {
///         try s.feed(chunk)
///         if let out = s.drain() {
///             // process out
///         }
///     }
///     guard s.isComplete else { throw DeflateError.malformed("incomplete") }
public final class StreamingInflate {
    private let wrapper: Wrapper
    private var state: State
    private var headerBuf: [UInt8]
    private var stream: InflateStream
    private var outputBuf: [UInt8]
    private var adler: UInt32
    private var crc: UInt32
    private var totalOutput: Int

    private enum State {
        case header
        case deflate
        case done
    }

    public init(
        wrapper: Wrapper,
        maxOutput: Int? = nil,
        maxRatio: Double = 0
    ) {
        self.wrapper = wrapper
        self.state = .header
        self.headerBuf = []
        self.stream = InflateStream(maxOutput: maxOutput, maxRatio: maxRatio)
        self.outputBuf = []
        self.adler = 1
        self.crc = 0xFFFFFFFF
        self.totalOutput = 0
    }

    /// Feed more input bytes.
    public func feed(_ bytes: [UInt8]) throws {
        switch state {
        case .header:
            try feedHeader(bytes)
        case .deflate:
            try feedDeflate(bytes)
        case .done:
            throw DeflateError.malformed("stream already complete")
        }
        // Drain the stream's output and update the checksums BEFORE
        // checking the trailer, so the CRC/Adler include the output
        // produced in this feed.
        drainStream()
        try checkComplete()
    }

    /// Return and clear the output buffer.
    public func drain() -> [UInt8] {
        let out = outputBuf
        outputBuf = []
        return out
    }

    /// Whether the stream is complete.
    public var isComplete: Bool { state == .done }

    /// The number of input bytes consumed so far.
    public var bytesConsumed: Int {
        switch state {
        case .header:
            return headerBuf.count
        case .deflate, .done:
            return headerBuf.count + stream.bytesConsumed
        }
    }

    /// The total number of output bytes produced so far.
    public var totalOutputCount: Int { totalOutput }

    // MARK: - Header

    private func headerLength() -> Int {
        switch wrapper {
        case .raw: return 0
        case .zlib: return 2
        case .gzip: return 10
        }
    }

    private var headerStart: Int = 0

    private func feedHeader(_ bytes: [UInt8]) throws {
        headerBuf.append(contentsOf: bytes)
        let minLen = headerLength()
        guard headerBuf.count >= minLen else { return }

        switch wrapper {
        case .raw:
            state = .deflate
            let data = headerBuf
            headerBuf = []
            try stream.feed(data)
        case .zlib:
            try parseZlibHeader()
            state = .deflate
            let data = Array(headerBuf[2...])
            headerBuf = []
            try stream.feed(data)
        case .gzip:
            try parseGzipHeader()
            state = .deflate
            let data = Array(headerBuf[headerStart...])
            headerBuf = []
            try stream.feed(data)
        }
    }

    private func parseZlibHeader() throws {
        let cmf = headerBuf[0]
        let flg = headerBuf[1]
        guard cmf & 0x0F == 8 else {
            throw DeflateError.malformed("zlib CMF: compression method not deflate")
        }
        guard (UInt16(cmf) << 8 | UInt16(flg)) % 31 == 0 else {
            throw DeflateError.malformed("zlib header check failed (CMF/FLG not divisible by 31)")
        }
    }

    private func parseGzipHeader() throws {
        guard headerBuf.count >= 10 else {
            throw DeflateError.malformed("gzip header too short")
        }
        guard headerBuf[0] == 0x1f, headerBuf[1] == 0x8b else {
            throw DeflateError.malformed("gzip magic number mismatch")
        }
        guard headerBuf[2] == 8 else {
            throw DeflateError.malformed("gzip compression method not deflate")
        }
        let flg = headerBuf[3]
        var pos = 10
        if flg & 4 != 0 {
            guard headerBuf.count >= pos + 2 else {
                throw DeflateError.malformed("FEXTRA length truncated")
            }
            let xlen = Int(headerBuf[pos]) | Int(headerBuf[pos + 1]) << 8
            pos += 2 + xlen
            guard headerBuf.count >= pos else {
                throw DeflateError.malformed("FEXTRA data truncated")
            }
        }
        if flg & 8 != 0 {
            while pos < headerBuf.count && headerBuf[pos] != 0 { pos += 1 }
            guard pos < headerBuf.count else {
                throw DeflateError.malformed("FNAME not null-terminated")
            }
            pos += 1
        }
        if flg & 16 != 0 {
            while pos < headerBuf.count && headerBuf[pos] != 0 { pos += 1 }
            guard pos < headerBuf.count else {
                throw DeflateError.malformed("FCOMMENT not null-terminated")
            }
            pos += 1
        }
        if flg & 2 != 0 {
            guard headerBuf.count >= pos + 2 else {
                throw DeflateError.malformed("gzip header overruns data")
            }
            pos += 2
        }
        headerStart = pos
    }

    // MARK: - Deflate

    private func feedDeflate(_ bytes: [UInt8]) throws {
        try stream.feed(bytes)
    }

    private func checkComplete() throws {
        guard stream.isComplete else { return }
        switch wrapper {
        case .raw:
            state = .done
        case .zlib, .gzip:
            // The trailer bytes are in the reader's remaining buffer.
            let trailer = stream.remainingBytes
            let need = wrapper == .zlib ? 4 : 8
            guard trailer.count >= need else {
                // Not enough trailer bytes yet; wait for more input.
                return
            }
            try processTrailer(Array(trailer.prefix(need)))
            state = .done
        }
    }

    private func processTrailer(_ trailer: [UInt8]) throws {
        switch wrapper {
        case .zlib:
            let a = UInt32(trailer[0]) << 24
                | UInt32(trailer[1]) << 16
                | UInt32(trailer[2]) << 8
                | UInt32(trailer[3])
            guard a == adler else {
                throw DeflateError.malformed("zlib Adler-32 mismatch")
            }
        case .gzip:
            let crcVal = UInt32(trailer[0]) | UInt32(trailer[1]) << 8
                | UInt32(trailer[2]) << 16 | UInt32(trailer[3]) << 24
            guard crcVal == CRC32.finalize(crc) else {
                throw DeflateError.malformed("gzip CRC-32 mismatch")
            }
            let isize = UInt32(trailer[4]) | UInt32(trailer[5]) << 8
                | UInt32(trailer[6]) << 16 | UInt32(trailer[7]) << 24
            guard Int(isize) == totalOutput % 0x100000000 else {
                throw DeflateError.malformed("gzip ISIZE mismatch")
            }
        case .raw:
            break
        }
    }

    // MARK: - Checksums

    /// Drain the stream's output buffer and update the checksums.
    private func drainStream() {
        let out = stream.drain()
        guard !out.isEmpty else { return }
        outputBuf.append(contentsOf: out)
        totalOutput += out.count
        adler = Adler32.update(adler, out)
        crc = CRC32.update(crc, out)
    }
}
