import Foundation

/// A streaming DEFLATE compressor (RFC 1951), with the zlib (RFC 1950) and
/// gzip (RFC 1952) wrappers. The compression level and wrapper are fixed at
/// creation; input is fed in with `feed`, `flush` forces everything fed so far
/// out as a complete block, and `finish` ends the stream and writes the
/// wrapper trailer. `drain` returns the compressed bytes produced so far.
///
/// Fed with no `flush`, the output is byte-identical to the one-shot
/// `Deflate.deflate` on the same input, because both run the same encoder on
/// the same bytes.
public final class StreamingDeflate {
    private let level: Int
    private let wrapper: Wrapper
    private var pending: [UInt8] = []
    private var output: [UInt8] = []
    private var headerWritten = false
    private var finished = false
    private var totalInput: Int = 0
    private var adler: UInt32
    private var crc: UInt32

    /// Create a streaming compressor.
    ///
    /// - Parameters:
    ///   - level: Compression level, 0 (stored) through 9 (best).
    ///   - wrapper: The wrapper to write.
    public init(level: Int, wrapper: Wrapper) {
        self.level = level
        self.wrapper = wrapper
        self.adler = Adler32.initial()
        self.crc = CRC32.initial()
    }

    /// Whether the stream has been finished and no more input is accepted.
    public var isComplete: Bool { finished }

    /// The number of input bytes fed so far.
    public var bytesConsumed: Int { totalInput }

    /// Feed more input bytes. They are buffered and added to the wrapper
    /// checksum; nothing is compressed until `flush` or `finish`.
    ///
    /// - Throws: `DeflateError` if the stream is already finished.
    public func feed(_ bytes: [UInt8]) throws {
        guard !finished else {
            throw DeflateError.malformed("stream already finished")
        }
        ensureHeader()
        pending.append(contentsOf: bytes)
        totalInput += bytes.count
        adler = Adler32.update(adler, bytes)
        crc = CRC32.update(crc, bytes)
    }

    /// End the current block and write an empty stored block (`00 00 FF FF`),
    /// so everything fed so far can be decoded at once. The DEFLATE stream is
    /// left open for more input.
    ///
    /// - Throws: `DeflateError` if the stream is already finished.
    public func flush() throws {
        guard !finished else {
            throw DeflateError.malformed("stream already finished")
        }
        ensureHeader()
        var w = BitWriter()
        if !pending.isEmpty {
            DeflateEncoder(input: pending, level: level).encodeInto(w: &w, finalBlock: false)
            pending.removeAll(keepingCapacity: true)
        }
        // Empty stored block (RFC 1951 section 3.2.3), bfinal = 0, so the
        // stream stays open. Emitted into the same `BitWriter` as the
        // preceding block so its `alignToByte()` pads the zero bits of a
        // mid-byte compressed block, and the 3 header bits land in that
        // padding. After a stored block (level 0) this is exactly the bytes
        // `00 00 FF FF`; after a compressed block (levels 1-9) the 3 header
        // bits share the last byte with the block's tail.
        DeflateEncoder(input: [], level: level).encodeStoredInto(w: &w, finalBlock: false)
        output.append(contentsOf: w.finalized())
    }

    /// End the stream: encode the remaining input as the final block, then
    /// write the wrapper trailer. After this, `drain` returns the complete
    /// stream and no more input is accepted.
    ///
    /// - Throws: `DeflateError` if the stream is already finished.
    public func finish() throws {
        guard !finished else {
            throw DeflateError.malformed("stream already finished")
        }
        ensureHeader()
        // Encode the remaining input as the final block. When there is no
        // remaining input this still runs the encoder on the empty input, so
        // the empty-stream output matches the one-shot encoder exactly (a
        // stored block at level 0, a Huffman block at levels 1-9).
        output.append(contentsOf: DeflateEncoder(input: pending, level: level).encode(finalBlock: true))
        pending.removeAll(keepingCapacity: true)
        appendTrailer()
        finished = true
    }

    /// Return and clear the compressed bytes produced so far.
    public func drain() -> [UInt8] {
        let out = output
        output.removeAll(keepingCapacity: true)
        return out
    }

    /// Write the wrapper header once, before the first raw DEFLATE byte.
    private func ensureHeader() {
        guard !headerWritten else { return }
        headerWritten = true
        switch wrapper {
        case .raw:
            break
        case .zlib:
            output.append(contentsOf: [0x78, 0x9C])
        case .gzip:
            output.append(contentsOf: [0x1F, 0x8B, 0x08, 0x00,
                                       0x00, 0x00, 0x00, 0x00,
                                       0x00, 0x03])
        }
    }

    /// Write the wrapper trailer (checksum and, for gzip, the input size).
    private func appendTrailer() {
        switch wrapper {
        case .raw:
            break
        case .zlib:
            let a = adler
            output.append(UInt8((a >> 24) & 0xFF))
            output.append(UInt8((a >> 16) & 0xFF))
            output.append(UInt8((a >> 8) & 0xFF))
            output.append(UInt8(a & 0xFF))
        case .gzip:
            let c = CRC32.finalize(crc)
            output.append(UInt8(c & 0xFF))
            output.append(UInt8((c >> 8) & 0xFF))
            output.append(UInt8((c >> 16) & 0xFF))
            output.append(UInt8((c >> 24) & 0xFF))
            let isize = UInt32(totalInput % 0x100000000)
            output.append(UInt8(isize & 0xFF))
            output.append(UInt8((isize >> 8) & 0xFF))
            output.append(UInt8((isize >> 16) & 0xFF))
            output.append(UInt8((isize >> 24) & 0xFF))
        }
    }
}

extension StreamingDeflate {
    /// `Data` overloads.
    public func feed(_ data: Data) throws {
        try feed([UInt8](data))
    }

    /// Return and clear the compressed bytes produced so far, as `Data`.
    public func drainData() -> Data {
        Data(drain())
    }
}
