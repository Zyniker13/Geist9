import Foundation

/// A canonical Huffman decode table built from a set of code lengths
/// (RFC 1951 section 3.2.2).
///
/// `codeLengths[symbol]` is the code length for that symbol (0 means the
/// symbol is unused). Decoding is table-driven: a primary table indexed by
/// the first `primaryWidth` bits holds either the symbol (for codes no longer
/// than `primaryWidth`) or a pointer to a second-level table (for longer
/// codes). Every bit-extension of a code is filled in its table, so a decode
/// is one or two peeks and one advance.
struct HuffmanCode {
    /// A primary-table entry, packed into one integer:
    /// - bits 0...8: the symbol (0...287), or the second-level table index
    ///   for a table entry.
    /// - bits 9...12: the code length (0...15).
    /// - bit 13: 1 when the entry points at a second-level table.
    ///
    /// Packing avoids the per-symbol enum switch of the old `Entry` type.
    private static let tableFlag = 1 << 13
    private static let lengthShift = 9
    /// Primary table, indexed by the first `primaryWidth` bits of the code.
    private let primary: [Int]
    /// Second-level tables, indexed by the bits after the first
    /// `primaryWidth`. Each entry is the symbol, or -1 if unused.
    private let secondary: [[Int]]
    /// Width (in bits) of each second-level table, i.e. the number of bits
    /// to peek to index it.
    private let secondaryWidths: [Int]
    /// Code length per symbol, for recovering the length of a second-level
    /// code.
    private let symbolLengths: [Int]
    /// Number of bits the primary table is indexed by.
    private let primaryWidth: Int
    /// The longest code length in the table.
    let maxLength: Int
    /// The number of symbols that have a nonzero code length.
    let symbolCount: Int

    /// Build a decode table from code lengths.
    ///
    /// - Parameter codeLengths: `codeLengths[symbol]` is the code length for
    ///   that symbol; 0 means the symbol is unused. Lengths must be 0...15.
    /// - Throws: `DeflateError.malformed` if the lengths are not a valid
    ///   canonical Huffman code (over-subscribed or incomplete, except the
    ///   single-symbol case, which uses a 1-bit code).
    init(codeLengths: [Int]) throws {
        var count = [Int](repeating: 0, count: 16)
        for len in codeLengths {
            guard len >= 0 && len <= 15 else {
                throw DeflateError.malformed("Huffman code length out of range")
            }
            if len > 0 { count[len] += 1 }
        }

        let used = count.dropFirst().reduce(0, +)
        guard used > 0 else {
            throw DeflateError.malformed("Huffman code has no symbols")
        }

        // The single-symbol case: one code of length 1.
        if used == 1 {
            guard count[1] == 1 else {
                throw DeflateError.malformed("single-symbol Huffman code must have length 1")
            }
            // The only valid code is 0 (one bit). Index 0 decodes it; index 1
            // (code 1) is invalid. A 0-width second-level table makes the
            // decode throw "invalid Huffman code" without peeking extra bits.
            var p = [Int](repeating: Self.tableFlag, count: 2)
            for (s, len) in codeLengths.enumerated() where len > 0 {
                p[0] = s | (1 << Self.lengthShift)
            }
            primary = p
            secondary = [[-1]]
            secondaryWidths = [0]
            symbolLengths = codeLengths
            primaryWidth = 1
            maxLength = 1
            symbolCount = 1
            return
        }

        // Kraft check: the sum of 2^-len over all codes must be <= 1
        // (Kraft-McMillan inequality for prefix codes). DEFLATE allows
        // incomplete codes for the literal/length and distance tables.
        // Compute as an integer: sum(2^(maxLen - len)) must be <= 2^maxLen.
        let maxLen = count.lastIndex(where: { $0 > 0 }) ?? 0
        var kraft = 0
        for len in 1...maxLen {
            kraft += count[len] << (maxLen - len)
        }
        guard kraft <= (1 << maxLen) else {
            throw DeflateError.malformed("Huffman code is over-subscribed (Kraft sum > 1)")
        }

        // First code of each length.
        var firstCode = [Int](repeating: 0, count: 16)
        var code = 0
        var prevLen = 0
        for len in 1...maxLen {
            code = (code + count[prevLen]) << 1
            firstCode[len] = code
            prevLen = len
        }

        // The primary table holds every code of length <= primaryWidth;
        // longer codes go to second-level tables. A width of 9 covers the
        // common case (fixed codes are at most 8 bits) with no second level.
        let width = min(maxLen, 9)
        var p = [Int](repeating: Self.tableFlag, count: 1 << width)
        var sec: [[Int]] = []
        var secW = [Int]()
        var nextCode = firstCode
        for (s, len) in codeLengths.enumerated() where len > 0 {
            let c = nextCode[len]
            nextCode[len] = c + 1
            if len <= width {
                // Fill every bit-extension of this code in the primary table.
                let base = c << (width - len)
                let span = 1 << (width - len)
                let entry = s | (len << Self.lengthShift)
                for i in 0..<span {
                    p[base + i] = entry
                }
            } else {
                // The code is longer than the primary width. The first
                // `width` bits (the high bits of the code) index the primary
                // table; the remaining `len - width` bits index the
                // second-level table.
                let hi = c >> (len - width)
                let lo = c & ((1 << (len - width)) - 1)
                while sec.count <= hi {
                    sec.append([Int](repeating: -1, count: 0))
                    secW.append(0)
                }
                let w = len - width
                if secW[hi] < w {
                    secW[hi] = w
                    sec[hi].append(contentsOf: [Int](repeating: -1, count: (1 << w) - sec[hi].count))
                }
                // Fill every bit-extension of this code's low bits within the
                // second-level table (which is `secW[hi]` bits wide).
                let ext = secW[hi] - (len - width)
                let base = lo << ext
                let span = 1 << ext
                for i in 0..<span {
                    sec[hi][base + i] = s
                }
                p[hi] = Self.tableFlag | hi
            }
        }
        primary = p
        secondary = sec
        secondaryWidths = secW
        symbolLengths = codeLengths
        primaryWidth = width
        maxLength = maxLen
        symbolCount = used
    }

    /// Decode the next code from the reader.
    ///
    /// - Returns: the decoded symbol.
    /// - Throws: `DeflateError.malformed` if the bit stream does not contain a
    ///   valid code.
    func decode(_ reader: inout BitReader) throws -> Int {
        // Peek up to the primary width. Near the end of a stream the last
        // code may be shorter than the primary width with only padding bits
        // after it, so there may be fewer than primaryWidth bits left. Peek
        // only what is available and left-shift the index to full width:
        // every bit-extension of a short code maps to the same primary-table
        // entry, so the base of its span is the right index. A short stream
        // throws "ran out of bits in Huffman code" before any bit is
        // consumed; the streaming decoder rewinds to that position and
        // retries on the next feed.
        //
        // `peekFill` fills the reader's real lookahead buffer (not a local
        // copy), so the `commit` below shifts it without refilling: one fill
        // per symbol instead of the peek-then-advance double fill.
        let avail = min(primaryWidth, reader.bitsRemaining)
        let v: UInt32
        do {
            v = try reader.peekFill(avail)
        } catch DeflateError.malformed(let msg) where msg == "ran out of bits" {
            throw DeflateError.malformed("ran out of bits in Huffman code")
        }
        let idx = Int(v) << (primaryWidth - avail)
        let entry = primary[idx]
        if entry & Self.tableFlag == 0 {
            // A symbol entry: the low bits are the symbol, bits 9...12 the
            // code length.
            let symbol = entry & 0x1FF
            let length = (entry >> Self.lengthShift) & 0xF
            do {
                try reader.commit(length)
            } catch DeflateError.malformed(let msg) where msg == "ran out of bits" {
                throw DeflateError.malformed("ran out of bits in Huffman code")
            }
            return symbol
        } else {
            // The code is longer than the primary width. The low bits of the
            // entry are the second-level table index. The secondary table
            // is `secW` bits wide and is indexed by the bits after the
            // primary prefix, left-aligned to `secW` bits. Peek the full
            // code width (primary + secondary) and take the bottom secW bits.
            // Same end-of-stream rule: peek only what is left.
            let index = entry & 0x1FF
            guard index < secondaryWidths.count else {
                throw DeflateError.malformed("invalid Huffman code")
            }
            let secW = secondaryWidths[index]
            let totalW = avail + secW
            let availTotal = min(totalW, reader.bitsRemaining)
            let full: UInt32
            do {
                full = try reader.peekFill(availTotal)
            } catch DeflateError.malformed(let msg) where msg == "ran out of bits" {
                throw DeflateError.malformed("ran out of bits in Huffman code")
            }
            // The secondary offset is the bottom secW bits of the peeked
            // value, which is the code's secondary part left-aligned to
            // secW bits (the table's width).
            let offset = Int(full) & ((1 << secW) - 1)
            guard offset < secondary[index].count else {
                throw DeflateError.malformed("invalid Huffman code")
            }
            let symbol = secondary[index][offset]
            if symbol < 0 {
                throw DeflateError.malformed("invalid Huffman code")
            }
            do {
                try reader.commit(symbolLengths[symbol])
            } catch DeflateError.malformed(let msg) where msg == "ran out of bits" {
                throw DeflateError.malformed("ran out of bits in Huffman code")
            }
            return symbol
        }
    }

    /// Canonical code values per symbol, matching the decoder's assignment.
    /// `codes[symbol]` is the code value; `lengths[symbol]` is its length
    /// (0 means the symbol is unused and its code is 0).
    static func codes(lengths: [Int]) -> [Int] {
        var count = [Int](repeating: 0, count: 16)
        for len in lengths { if len > 0 { count[len] += 1 } }
        let maxLen = count.lastIndex(where: { $0 > 0 }) ?? 0
        guard maxLen > 0 else { return [Int](repeating: 0, count: lengths.count) }
        var firstCode = [Int](repeating: 0, count: 16)
        var code = 0
        var prevLen = 0
        for len in 1...maxLen {
            code = (code + count[prevLen]) << 1
            firstCode[len] = code
            prevLen = len
        }
        var codes = [Int](repeating: 0, count: lengths.count)
        var nextCode = firstCode
        for (s, len) in lengths.enumerated() where len > 0 {
            codes[s] = nextCode[len]
            nextCode[len] += 1
        }
        return codes
    }

    /// Decode the next code without throwing, for the fast decode loop.
    ///
    /// The caller must guarantee at least `primaryWidth` bits remain in
    /// `reader` (and, for a second-level code, `primaryWidth + secW`). On
    /// success it commits the code and returns the symbol. It returns -1 if
    /// the bits do not form a valid code, so the caller can fall back to the
    /// careful throwing `decode` near the ends of the stream.
    ///
    /// - Returns: the decoded symbol, or -1 for an invalid code.
    @discardableResult
    func decodeFast(_ reader: inout BitReader) -> Int {
        let v = reader.peekFillFast(primaryWidth)
        let idx = Int(v)
        let entry = primary[idx]
        if entry & Self.tableFlag == 0 {
            let symbol = entry & 0x1FF
            let length = (entry >> Self.lengthShift) & 0xF
            reader.commitFast(length)
            return symbol
        }
        // Second-level code.
        let index = entry & 0x1FF
        guard index < secondaryWidths.count else { return -1 }
        let secW = secondaryWidths[index]
        let full = reader.peekFillFast(primaryWidth + secW)
        let offset = Int(full) & ((1 << secW) - 1)
        guard offset < secondary[index].count else { return -1 }
        let symbol = secondary[index][offset]
        if symbol < 0 { return -1 }
        reader.commitFast(symbolLengths[symbol])
        return symbol
    }
}
