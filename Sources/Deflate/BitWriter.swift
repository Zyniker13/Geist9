import Foundation

/// A bit writer that packs bits least-significant first within each byte,
/// as RFC 1951 section 3.1.1 requires. Fixed-width fields and extra bits
/// are written least-significant bit first; Huffman codes are written
/// most-significant bit first.
public struct BitWriter {
    private var bytes: [UInt8]
    private var bitBuf: UInt32
    private var bitCount: Int

    public init() {
        bytes = []
        bitBuf = 0
        bitCount = 0
    }

    /// The number of bits written so far (including the partial byte).
    public var bitCountWritten: Int {
        bytes.count * 8 + bitCount
    }

    /// The number of whole bytes currently flushed.
    public var byteCount: Int { bytes.count }

    /// Append a single bit.
    private mutating func writeBit(_ bit: Int) {
        bitBuf |= UInt32(bit & 1) << UInt32(bitCount)
        bitCount += 1
        if bitCount == 8 {
            bytes.append(UInt8(bitBuf & 0xFF))
            bitBuf = 0
            bitCount = 0
        }
    }

    /// Write `count` bits of `value`, least-significant bit first.
    /// Used for fixed-width fields (LEN, NLEN, HLIT, ...) and extra bits.
    public mutating func writeBits(_ value: Int, count: Int) {
        precondition(count >= 0 && count <= 32, "bit count out of range")
        for i in 0..<count {
            writeBit((value >> i) & 1)
        }
    }

    /// Write a Huffman code of `length` bits, most-significant bit first.
    /// The code's top bit is emitted first, so it becomes the least
    /// significant bit of the output byte, matching the decoder.
    public mutating func writeCode(_ code: Int, length: Int) {
        precondition(length >= 0 && length <= 32, "code length out of range")
        for i in stride(from: length - 1, through: 0, by: -1) {
            writeBit((code >> i) & 1)
        }
    }

    /// Flush any partial byte, zero-padding the remaining bits.
    public mutating func flush() {
        if bitCount > 0 {
            bytes.append(UInt8(bitBuf & 0xFF))
            bitBuf = 0
            bitCount = 0
        }
    }

    /// Pad with zero bits until the next byte boundary.
    public mutating func alignToByte() {
        if bitCount > 0 {
            writeBits(0, count: 8 - bitCount)
        }
    }

    /// The bytes written so far (the partial byte is not included).
    public var output: [UInt8] { bytes }

    /// Append whole bytes without bit packing (used for stored-block data).
    /// Requires the writer to be byte-aligned.
    public mutating func writeRawBytes(_ bytes: ArraySlice<UInt8>) {
        precondition(bitCount == 0, "writeRawBytes requires byte alignment")
        for b in bytes {
            self.bytes.append(b)
        }
    }

    /// The bytes after flushing the partial byte.
    public func finalized() -> [UInt8] {
        var b = self
        b.flush()
        return b.bytes
    }

    /// Append another writer's complete bit stream (whole bytes and the
    /// partial byte) to this one, continuing from this writer's current bit
    /// position. Used to concatenate whole-block encodings without
    /// zero-padding the boundary between them.
    ///
    /// The other writer's bits are re-emitted bit by bit (least-significant
    /// first within each byte), so they land at the correct bit position in
    /// this writer's stream. Copying the raw byte/buffer state instead would
    /// drop this writer's partial byte and shift the other writer's bits.
    public mutating func appendState(from other: BitWriter) {
        if bitCount == 0 {
            // Fast path: byte-aligned, so copy whole bytes and the partial
            // byte directly.
            bytes.append(contentsOf: other.bytes)
            bitBuf = other.bitBuf
            bitCount = other.bitCount
            return
        }
        // Otherwise re-emit the other writer's bits bit by bit (least-
        // significant first within each byte) so they continue from this
        // writer's current bit position.
        for byte in other.bytes {
            for i in 0 ..< 8 {
                writeBit(Int((byte >> i) & 1))
            }
        }
        for i in 0 ..< other.bitCount {
            writeBit(Int((other.bitBuf >> i) & 1))
        }
    }
}
