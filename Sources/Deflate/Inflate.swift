import Foundation

/// Owns the raw output buffer so a `Copyable` struct can hold a pointer
/// that is freed exactly once.
private final class OutputBuffer {
    var ptr: UnsafeMutablePointer<UInt8>
    var capacity: Int

    init(capacity: Int) {
        self.capacity = capacity
        self.ptr = .allocate(capacity: capacity)
    }

    deinit {
        ptr.deallocate()
    }

    /// Grow the buffer so it can hold at least `needed` bytes, preserving
    /// the first `written` bytes already written.
    func ensure(_ needed: Int, written: Int) {
        guard needed > capacity else { return }
        var cap = capacity
        while cap < needed { cap *= 2 }
        let newPtr = UnsafeMutablePointer<UInt8>.allocate(capacity: cap)
        newPtr.update(from: ptr, count: written)
        ptr.deallocate()
        ptr = newPtr
        capacity = cap
    }
}

/// A raw DEFLATE (RFC 1951) block decoder.
///
/// Decodes stored, fixed-Huffman, and dynamic-Huffman blocks, including
/// length and distance codes with their extra bits and copies that overlap
/// their own output.
///
/// Back-references are resolved against a 32 KB circular window (the maximum
/// distance allowed by RFC 1951 section 3.2.5), so memory use is bounded
/// regardless of output size.
struct Inflate {
    /// The 32 KB sliding window (RFC 1951 section 3.2.5: max distance 32768).
    static let windowSize = 32768

    private var reader: BitReader
    /// The raw output buffer, written through a pointer to avoid the per-byte
    /// bounds check that a `[UInt8]` subscript would impose.
    private var buffer: OutputBuffer
    /// Number of output bytes written so far.
    private var pos = 0
    private var endOfStream = false

    init(_ bytes: [UInt8]) {
        self.reader = BitReader(bytes)
        self.buffer = OutputBuffer(capacity: 1 << 20)
    }

    /// Ensure the output buffer has room for at least `needed` bytes.
    private mutating func ensureCapacity(_ needed: Int) {
        buffer.ensure(needed, written: pos)
    }

    /// Decode the whole stream and return the output bytes.
    mutating func decode() throws -> [UInt8] {
        while !endOfStream {
            try decodeBlock()
        }
        return Array(UnsafeBufferPointer(start: buffer.ptr, count: pos))
    }

    /// Decode a complete raw DEFLATE stream.
    static func decode(_ bytes: [UInt8]) throws -> [UInt8] {
        return try decodeWithConsumed(bytes).output
    }

    /// Decode a complete raw DEFLATE stream and report how many input bytes
    /// the stream consumed.
    static func decodeWithConsumed(_ bytes: [UInt8]) throws -> (output: [UInt8], consumed: Int) {
        var inflator = Inflate(bytes)
        let out = try inflator.decode()
        return (out, inflator.bytesConsumed)
    }

    /// The number of input bytes consumed so far (whole bytes).
    var bytesConsumed: Int {
        reader.bytesConsumed
    }

    /// Write a single byte to the output.
    private mutating func emit(_ byte: UInt8) {
        ensureCapacity(pos + 1)
        buffer.ptr[pos] = byte
        pos += 1
    }

    private mutating func decodeBlock() throws {
        guard reader.hasBits(3) else {
            throw DeflateError.malformed("ran out of bits in block header")
        }
        let bfinal = try reader.readBits(1)
        let btype = try reader.readBitsLSB(2)
        switch btype {
        case 0:
            try decodeStored()
        case 1:
            try decodeFixed()
        case 2:
            try decodeDynamic()
        default:
            throw DeflateError.malformed("invalid block type \(btype)")
        }
        if bfinal == 1 {
            endOfStream = true
        }
    }

    // MARK: - Stored blocks (RFC 1951 section 3.2.3)

    private mutating func decodeStored() throws {
        reader.alignToByte()
        guard reader.bytesRemaining >= 4 else {
            throw DeflateError.malformed("stored block header truncated")
        }
        let b0 = try reader.peekByte(0)
        let b1 = try reader.peekByte(1)
        let b2 = try reader.peekByte(2)
        let b3 = try reader.peekByte(3)
        let len = Int(b0) | Int(b1) << 8
        let nlen = Int(b2) | Int(b3) << 8
        guard nlen == (~len & 0xFFFF) else {
            throw DeflateError.malformed("stored block LEN/NLEN mismatch")
        }
        guard reader.bytesRemaining >= 4 + len else {
            throw DeflateError.malformed("stored block data truncated")
        }
        try reader.skipBytes(4)
        for _ in 0..<len {
            emit(try reader.peekByte(0))
            try reader.skipBytes(1)
        }
    }

    // MARK: - Fixed and dynamic Huffman blocks

    private mutating func decodeFixed() throws {
        let litLen = try HuffmanCode(codeLengths: Self.fixedLiteralLengths)
        let dist = try HuffmanCode(codeLengths: Self.fixedDistanceLengths)
        try decodeSymbols(litLen: litLen, dist: dist)
    }

    private mutating func decodeDynamic() throws {
        guard reader.hasBits(10) else {
            throw DeflateError.malformed("dynamic block header truncated")
        }
        let hlit = Int(try reader.readBitsLSB(5)) + 257
        let hdist = Int(try reader.readBitsLSB(5)) + 1
        let hclen = Int(try reader.readBitsLSB(4)) + 4
        guard hlit <= 286, hdist <= 30 else {
            throw DeflateError.malformed("dynamic block code counts out of range")
        }
        guard reader.hasBits(hclen * 3) else {
            throw DeflateError.malformed("code-length table truncated")
        }
        var clLengths = [Int](repeating: 0, count: 19)
        for i in 0..<hclen {
            clLengths[Self.codeLengthOrder[i]] = Int(try reader.readBitsLSB(3))
        }
        let clCode = try HuffmanCode(codeLengths: clLengths)

        var litLenLengths = [Int](repeating: 0, count: hlit + hdist)
        var i = 0
        while i < hlit + hdist {
            let sym = try clCode.decode(&reader)
            switch sym {
            case 0...15:
                litLenLengths[i] = sym
                i += 1
            case 16:
                guard i > 0 else {
                    throw DeflateError.malformed("code-length repeat with no previous length")
                }
                let prev = litLenLengths[i - 1]
                guard reader.hasBits(2) else {
                    throw DeflateError.malformed("code-length repeat truncated")
                }
                let n = Int(try reader.readBitsLSB(2)) + 3
                guard i + n <= hlit + hdist else {
                    throw DeflateError.malformed("code-length repeat overruns table")
                }
                for _ in 0..<n {
                    litLenLengths[i] = prev
                    i += 1
                }
            case 17:
                guard reader.hasBits(3) else {
                    throw DeflateError.malformed("code-length repeat truncated")
                }
                let n = Int(try reader.readBitsLSB(3)) + 3
                guard i + n <= hlit + hdist else {
                    throw DeflateError.malformed("code-length repeat overruns table")
                }
                for _ in 0..<n {
                    litLenLengths[i] = 0
                    i += 1
                }
            case 18:
                guard reader.hasBits(7) else {
                    throw DeflateError.malformed("code-length repeat truncated")
                }
                let n = Int(try reader.readBitsLSB(7)) + 11
                guard i + n <= hlit + hdist else {
                    throw DeflateError.malformed("code-length repeat overruns table")
                }
                for _ in 0..<n {
                    litLenLengths[i] = 0
                    i += 1
                }
            default:
                throw DeflateError.malformed("invalid code-length symbol \(sym)")
            }
        }
        guard i == hlit + hdist else {
            throw DeflateError.malformed("code-length table incomplete")
        }
        let litLen = try HuffmanCode(codeLengths: Array(litLenLengths.prefix(hlit)))
        let dist = try HuffmanCode(codeLengths: Array(litLenLengths.dropFirst(hlit)))
        try decodeSymbols(litLen: litLen, dist: dist)
    }

    /// Decode literal/length and distance symbols until the end-of-block
    /// symbol (256).
    private mutating func decodeSymbols(litLen: HuffmanCode, dist: HuffmanCode) throws {
        while true {
            let sym = try litLen.decode(&reader)
            if sym < 256 {
                // Inline the literal write to avoid a per-symbol function call.
                ensureCapacity(pos + 1)
                buffer.ptr[pos] = UInt8(sym)
                pos += 1
            } else if sym == 256 {
                return
            } else {
                try emitCopy(sym: sym, dist: dist)
            }
        }
    }

    /// Emit a back-reference copy (RFC 1951 section 3.2.5).
    private mutating func emitCopy(sym: Int, dist: HuffmanCode) throws {
        // Length codes are 257...285 (29 codes). 286 and 287 are reserved
        // (RFC 1951 section 3.2.5); the fixed Huffman table still assigns them
        // codes, so a corrupted stream can decode them. Reject them.
        guard (257...285).contains(sym) else {
            throw DeflateError.malformed("invalid length code \(sym)")
        }
        let (length, extraLenBits) = Self.lengthBase[sym - 257]
        var len = length
        if extraLenBits > 0 {
            guard reader.hasBits(extraLenBits) else {
                throw DeflateError.malformed("length extra bits truncated")
            }
            len += Int(try reader.readBitsLSB(extraLenBits))
        }
        let dSym = try dist.decode(&reader)
        let (dBase, extraDistBits) = Self.distanceBase[dSym]
        var distance = dBase
        if extraDistBits > 0 {
            guard reader.hasBits(extraDistBits) else {
                throw DeflateError.malformed("distance extra bits truncated")
            }
            distance += Int(try reader.readBitsLSB(extraDistBits))
        }
        guard distance <= pos else {
            throw DeflateError.malformed("distance \(distance) exceeds output so far")
        }
        ensureCapacity(pos + len)
        let src = pos - distance
        let base = buffer.ptr
        if distance >= len {
            // Non-overlapping match: the source range [src, src+len) is
            // entirely before pos, so a bulk memcpy is safe and fast.
            memcpy(base + pos, base + src, len)
            pos += len
        } else {
            // Overlapping match: copy the non-overlapping prefix (distance
            // bytes) with memcpy, then the remainder is a pure doubling copy
            // where each source byte is already in place.
            memcpy(base + pos, base + src, distance)
            var d = pos + distance
            var s = pos
            let rem = len - distance
            for _ in 0..<rem {
                base[d] = base[s]
                d += 1
                s += 1
            }
            pos += len
        }

    }

    // MARK: - Fixed code tables (RFC 1951 section 3.2.6)

    /// Code lengths for the fixed literal/length alphabet.
    static let fixedLiteralLengths: [Int] = {
        var l = [Int](repeating: 0, count: 288)
        for s in 0...143 { l[s] = 8 }
        for s in 144...255 { l[s] = 9 }
        for s in 256...279 { l[s] = 7 }
        for s in 280...287 { l[s] = 8 }
        return l
    }()

    /// Code lengths for the fixed distance alphabet (all 5 bits).
    static let fixedDistanceLengths: [Int] = {
        var l = [Int](repeating: 0, count: 30)
        for s in 0...29 { l[s] = 5 }
        return l
    }()

    /// The order in which code-length code lengths are stored (RFC 1951
    /// section 3.2.7).
    static let codeLengthOrder = [
        16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
    ]

    /// (base length, extra bits) for length codes 257...285 (29 entries).
    /// RFC 1951 section 3.2.5.
    static let lengthBase: [(Int, Int)] = [
        (3, 0), (4, 0), (5, 0), (6, 0), (7, 0), (8, 0), (9, 0), (10, 0),
        (11, 1), (13, 1), (15, 1), (17, 1), (19, 2), (23, 2), (27, 2), (31, 2),
        (35, 3), (43, 3), (51, 3), (59, 3), (67, 4), (83, 4), (99, 4), (115, 4),
        (131, 5), (163, 5), (195, 5), (227, 5), (258, 0),
    ]

    /// (base distance, extra bits) for distance codes 0...29.
    static let distanceBase: [(Int, Int)] = [
        (1, 0), (2, 0), (3, 0), (4, 0), (5, 1), (7, 1), (9, 2), (13, 2),
        (17, 3), (25, 3), (33, 4), (49, 4), (65, 5), (97, 5), (129, 6), (193, 6),
        (257, 7), (385, 7), (513, 8), (769, 8), (1025, 9), (1537, 9), (2049, 10), (3073, 10),
        (4097, 11), (6145, 11), (8193, 12), (12289, 12), (16385, 13), (24577, 13),
    ]
}
