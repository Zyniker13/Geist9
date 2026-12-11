/// A bit reader that reads bits least-significant first, as RFC 1951
/// section 3.1.1 requires.
///
/// Bits are consumed from the low bit of each byte upward. A stream of bytes
/// is a sequence of 8-bit groups; the first bit read is bit 0 of the first
/// byte.
struct BitReader {
    private var bytes: [UInt8]
    private var byteIndex: Int
    private var bitInByte: Int   // 0..<8, the next bit to read

    init(_ bytes: [UInt8] = []) {
        self.bytes = bytes
        self.byteIndex = 0
        self.bitInByte = 0
    }

    /// Append more input bytes (for streaming).
    mutating func append(_ more: [UInt8]) {
        bytes.append(contentsOf: more)
    }

    /// The number of bits remaining that can still be read.
    var bitsRemaining: Int {
        bytes.count * 8 - (byteIndex * 8 + bitInByte)
    }

    /// Whether there are at least `count` bits left to read.
    func hasBits(_ count: Int) -> Bool {
        bitsRemaining >= count
    }

    /// Read `count` bits, least-significant first, and return them as an
    /// integer in the range 0 ..< 2^count. The first bit read becomes the most
    /// significant bit of the result (the convention Huffman codes use).
    ///
    /// - Throws: `DeflateError.malformed` if fewer than `count` bits remain.
    mutating func readBits(_ count: Int) throws -> UInt32 {
        guard hasBits(count) else {
            throw DeflateError.malformed("ran out of bits")
        }
        var value: UInt32 = 0
        for _ in 0..<count {
            let bit = (bytes[byteIndex] >> bitInByte) & 1
            value = (value << 1) | UInt32(bit)
            bitInByte += 1
            if bitInByte == 8 {
                bitInByte = 0
                byteIndex += 1
            }
        }
        return value
    }

    /// Read `count` bits and return them as an integer where the first bit
    /// read is the least significant bit (the convention DEFLATE fixed-width
    /// fields use, per RFC 1951 section 3.1.1).
    ///
    /// - Throws: `DeflateError.malformed` if fewer than `count` bits remain.
    mutating func readBitsLSB(_ count: Int) throws -> UInt32 {
        guard hasBits(count) else {
            throw DeflateError.malformed("ran out of bits")
        }
        var value: UInt32 = 0
        for i in 0..<count {
            let bit = (bytes[byteIndex] >> bitInByte) & 1
            value |= UInt32(bit) << i
            bitInByte += 1
            if bitInByte == 8 {
                bitInByte = 0
                byteIndex += 1
            }
        }
        return value
    }

    /// Align the reader to the next byte boundary.
    mutating func alignToByte() {
        if bitInByte != 0 {
            bitInByte = 0
            byteIndex += 1
        }
    }

    /// Move the read position back by `count` bits.
    ///
    /// Used by the streaming decoder to back up a partially-consumed
    /// variable-length code when the input runs out mid-code, so the next
    /// feed retries from the same position.
    mutating func rewind(_ count: Int) {
        var pos = byteIndex * 8 + bitInByte
        pos -= count
        if pos < 0 { pos = 0 }
        byteIndex = pos / 8
        bitInByte = pos % 8
    }

    /// The absolute bit offset of the current read position.
    var bitPosition: Int { byteIndex * 8 + bitInByte }

    /// Move the read position to an absolute bit offset.
    mutating func rewindTo(_ position: Int) {
        let pos = max(0, position)
        byteIndex = pos / 8
        bitInByte = pos % 8
    }

    /// The number of input bytes consumed so far (whole bytes).
    var bytesConsumed: Int {
        byteIndex + (bitInByte == 0 ? 0 : 1)
    }

    /// The number of whole bytes remaining from the current byte position.
    /// Only meaningful when aligned to a byte boundary.
    var bytesRemaining: Int {
        bytes.count - byteIndex
    }

    /// The bytes from the next byte boundary to the end (for extracting
    /// trailer data after the DEFLATE stream ends).
    var remainingBytes: [UInt8] {
        let start = byteIndex + (bitInByte == 0 ? 0 : 1)
        guard start <= bytes.count else { return [] }
        return Array(bytes[start...])
    }

    /// Peek at the byte `offset` whole bytes ahead of the current position,
    /// without consuming it. Requires byte alignment.
    ///
    /// - Throws: `DeflateError.malformed` if the offset is past the end.
    func peekByte(_ offset: Int) throws -> UInt8 {
        let idx = byteIndex + offset
        guard idx >= 0, idx < bytes.count else {
            throw DeflateError.malformed("peek past end of input")
        }
        return bytes[idx]
    }

    /// Skip `count` whole bytes. Requires byte alignment.
    ///
    /// - Throws: `DeflateError.malformed` if the skip would go past the end.
    mutating func skipBytes(_ count: Int) throws {
        let idx = byteIndex + count
        guard idx >= 0, idx <= bytes.count else {
            throw DeflateError.malformed("skip past end of input")
        }
        byteIndex = idx
    }
}
