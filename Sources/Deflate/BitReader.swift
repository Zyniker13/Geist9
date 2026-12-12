/// A bit reader that reads bits least-significant first, as RFC 1951
/// section 3.1.1 requires.
///
/// Bits are consumed from the low bit of each byte upward. A stream of bytes
/// is a sequence of 8-bit groups; the first bit read is bit 0 of the first
/// byte.
///
/// The reader keeps a 64-bit lookahead buffer so that Huffman decoding can
/// peek at a whole code at once instead of reading one bit at a time. The
/// buffer holds the bits starting at the current position: bit 0 of the
/// buffer is the next bit to read. The absolute bit offset (`bitPos`) is the
/// source of truth and is what `rewindTo` restores.
struct BitReader {
    private var bytes: [UInt8]
    /// Absolute bit offset of the next bit to read (source of truth).
    private var bitPos: Int
    /// Lookahead bits, least-significant first: bit 0 is the next bit to read.
    private var buf: UInt64 = 0
    /// How many valid bits are in `buf` (bits 0..<bufCount).
    private var bufCount: Int = 0

    init(_ bytes: [UInt8] = []) {
        self.bytes = bytes
        self.bitPos = 0
    }

    /// Append more input bytes (for streaming).
    mutating func append(_ more: [UInt8]) {
        bytes.append(contentsOf: more)
    }

    /// The number of bits remaining that can still be read.
    var bitsRemaining: Int {
        bytes.count * 8 - bitPos
    }

    /// Whether there are at least `count` bits left to read.
    func hasBits(_ count: Int) -> Bool {
        bitsRemaining >= count
    }

    /// Fill the lookahead buffer to at least `count` bits and return the top
    /// `count` bits reversed to MSB-first, without consuming them.
    ///
    /// Unlike `peekFill`, this does not throw: the caller must guarantee at
    /// least `count` bits remain (via `hasBits`). It is the fast path used by
    /// the decode loop while the input is comfortably long; near the ends the
    /// careful throwing `peekFill` is used instead.
    mutating func peekFillFast(_ count: Int) -> UInt32 {
        ensure(count)
        let raw = buf & ((UInt64(1) << UInt64(count)) - 1)
        return UInt32(Self.reverseBits(raw, count))
    }

    /// Consume `count` bits from the lookahead buffer without checking.
    ///
    /// The caller must guarantee at least `count` bits remain. This is the
    /// fast-path counterpart of `commit`.
    mutating func commitFast(_ count: Int) {
        buf >>= UInt64(count)
        bufCount -= count
        bitPos += count
    }

    /// Read `count` bits least-significant-first without throwing.
    ///
    /// The caller must guarantee at least `count` bits remain. This is the
    /// fast-path counterpart of `readBitsLSB`, used by the decode loop while
    /// the input is comfortably long.
    mutating func readBitsLSBFast(_ count: Int) -> UInt32 {
        ensure(count)
        let value = buf & ((UInt64(1) << UInt64(count)) - 1)
        buf >>= UInt64(count)
        bufCount -= count
        bitPos += count
        return UInt32(value)
    }

    /// Load more bits into the lookahead buffer until it holds at least
    /// `count` bits (or the input runs out).
    ///
    /// Loads a whole 64-bit word at a time from the byte stream when at
    /// least 8 bytes remain from the current bit position, so the common
    /// case is one load per refill instead of up to `count` one-byte loads.
    /// Near the end of the input it falls back to one byte per pass, so the
    /// buffer always gains at least one bit per pass while input remains and
    /// the loop terminates.
    private mutating func ensure(_ count: Int) {
        while bufCount < count {
            let loadPos = bitPos + bufCount
            let byteIdx = loadPos / 8
            let bitOff = loadPos % 8
            // Fast path: a full 64-bit word is available from `byteIdx` and
            // the buffer can take all of it. Read it unaligned-safe with
            // byte loads (the stream is not 8-byte aligned in general).
            if bufCount == 0 && byteIdx + 8 <= bytes.count {
                var word: UInt64 = 0
                for k in 0..<8 {
                    word |= UInt64(bytes[byteIdx + k]) << UInt64(8 * k)
                }
                buf = word >> UInt64(bitOff)
                bufCount = 64 - bitOff
                continue
            }
            if byteIdx >= bytes.count { break }
            let take = min(8 - bitOff, 64 - bufCount)
            let value = UInt64(bytes[byteIdx]) >> UInt64(bitOff)
            buf |= value << UInt64(bufCount)
            bufCount += take
        }
    }

    /// Consume `count` bits from the lookahead buffer without reading them.
    ///
    /// - Throws: `DeflateError.malformed` if fewer than `count` bits remain.
    mutating func advance(_ count: Int) throws {
        guard hasBits(count) else {
            throw DeflateError.malformed("ran out of bits")
        }
        ensure(count)
        buf >>= UInt64(count)
        bufCount -= count
        bitPos += count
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
        ensure(count)
        let raw = buf & ((UInt64(1) << UInt64(count)) - 1)
        let value = Self.reverseBits(raw, count)
        buf >>= UInt64(count)
        bufCount -= count
        bitPos += count
        return UInt32(value)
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
        ensure(count)
        let value = buf & ((UInt64(1) << UInt64(count)) - 1)
        buf >>= UInt64(count)
        bufCount -= count
        bitPos += count
        return UInt32(value)
    }

    /// Fill the lookahead buffer to at least `count` bits and return the top
    /// `count` bits reversed to MSB-first, without consuming them. Unlike a
    /// pure peek, this fills the real buffer, so a following `commit` can
    /// shift it without refilling.
    ///
    /// - Throws: `DeflateError.malformed` if fewer than `count` bits remain.
    mutating func peekFill(_ count: Int) throws -> UInt32 {
        guard hasBits(count) else {
            throw DeflateError.malformed("ran out of bits")
        }
        ensure(count)
        let raw = buf & ((UInt64(1) << UInt64(count)) - 1)
        return UInt32(Self.reverseBits(raw, count))
    }

    /// Consume `count` bits from the lookahead buffer, which must already
    /// hold at least `count` valid bits (e.g. from a prior `peekFill`).
    ///
    /// - Throws: `DeflateError.malformed` if fewer than `count` bits remain.
    mutating func commit(_ count: Int) throws {
        guard hasBits(count) else {
            throw DeflateError.malformed("ran out of bits")
        }
        buf >>= UInt64(count)
        bufCount -= count
        bitPos += count
    }

    /// Align the reader to the next byte boundary.
    mutating func alignToByte() {
        let rem = bitPos % 8
        if rem != 0 {
            try? advance(8 - rem)
        }
    }

    /// Move the read position back by `count` bits.
    ///
    /// Used by the streaming decoder to back up a partially-consumed
    /// variable-length code when the input runs out mid-code, so the next
    /// feed retries from the same position.
    mutating func rewind(_ count: Int) {
        let pos = bitPos - count
        if pos < 0 { return }
        bitPos = pos
        buf = 0
        bufCount = 0
    }

    /// The absolute bit offset of the current read position.
    var bitPosition: Int { bitPos }

    /// Move the read position to an absolute bit offset.
    mutating func rewindTo(_ position: Int) {
        let pos = max(0, position)
        bitPos = pos
        buf = 0
        bufCount = 0
    }

    /// The number of input bytes consumed so far (whole bytes).
    var bytesConsumed: Int {
        (bitPos + 7) / 8
    }

    /// The number of whole bytes remaining from the current byte position.
    /// Only meaningful when aligned to a byte boundary.
    var bytesRemaining: Int {
        bytes.count - bitPos / 8
    }

    /// The bytes from the next byte boundary to the end (for extracting
    /// trailer data after the DEFLATE stream ends).
    var remainingBytes: [UInt8] {
        let start = (bitPos + 7) / 8
        guard start <= bytes.count else { return [] }
        return Array(bytes[start...])
    }

    /// Peek at the byte `offset` whole bytes ahead of the current position,
    /// without consuming it. Requires byte alignment.
    ///
    /// - Throws: `DeflateError.malformed` if the offset is past the end.
    func peekByte(_ offset: Int) throws -> UInt8 {
        let idx = bitPos / 8 + offset
        guard idx >= 0, idx < bytes.count else {
            throw DeflateError.malformed("peek past end of input")
        }
        return bytes[idx]
    }

    /// Skip `count` whole bytes. Requires byte alignment.
    ///
    /// - Throws: `DeflateError.malformed` if the skip would go past the end.
    mutating func skipBytes(_ count: Int) throws {
        let idx = bitPos / 8 + count
        guard idx >= 0, idx <= bytes.count else {
            throw DeflateError.malformed("skip past end of input")
        }
        bitPos = idx * 8
        buf = 0
        bufCount = 0
    }

    /// Reverse the low `count` bits of `value` using a 16-bit lookup table.
    /// `count` must be 0...16.
    private static let rev16: [UInt16] = {
        var t = [UInt16](repeating: 0, count: 65536)
        for i in 0..<65536 {
            var v = UInt16(i)
            var r: UInt16 = 0
            for _ in 0..<16 {
                r = (r << 1) | (v & 1)
                v >>= 1
            }
            t[i] = r
        }
        return t
    }()

    private static func reverseBits(_ value: UInt64, _ count: Int) -> UInt64 {
        if count <= 16 {
            return UInt64(rev16[Int(value & 0xFFFF)]) >> UInt64(16 - count)
        } else {
            // value has `count` significant bits (17...32). Split into the
            // low 16 and the high (count-16). Reversing `count` bits puts the
            // reversed high bits in the low positions and the reversed low
            // bits in the high positions.
            let lo = rev16[Int(value & 0xFFFF)]
            let hi = rev16[Int((value >> 16) & 0xFFFF)]
            return (UInt64(lo) << UInt64(count - 16)) | (UInt64(hi) >> UInt64(32 - count))
        }
    }
}
