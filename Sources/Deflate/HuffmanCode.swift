import Foundation

/// A canonical Huffman decode table built from a set of code lengths
/// (RFC 1951 section 3.2.2).
///
/// `codeLengths[symbol]` is the code length for that symbol (0 means the
/// symbol is unused). The table maps each (length, code) pair to its symbol.
struct HuffmanCode {
    /// Maps (code length, code value) to the symbol it decodes to.
    ///
    /// Keyed by length so that a code value that is a prefix of a longer code
    /// is not mistaken for the longer code.
    private let table: [Int: [UInt32: Int]]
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
            var t: [Int: [UInt32: Int]] = [:]
            for (s, len) in codeLengths.enumerated() where len > 0 {
                t[1, default: [:]][0] = s
            }
            table = t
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

        // Assign codes to symbols in order. Symbols of a given length get
        // codes starting from that length's first code.
        var t: [Int: [UInt32: Int]] = [:]
        var nextCode = firstCode
        for (s, len) in codeLengths.enumerated() where len > 0 {
            let c = nextCode[len]
            t[len, default: [:]][UInt32(c)] = s
            nextCode[len] = c + 1
        }
        table = t
        maxLength = maxLen
        symbolCount = used
    }

    /// Decode the next code from the reader.
    ///
    /// - Returns: the decoded symbol.
    /// - Throws: `DeflateError.malformed` if the bit stream does not contain a
    ///   valid code.
    func decode(_ reader: inout BitReader) throws -> Int {
        var code: UInt32 = 0
        for len in 1...maxLength {
            guard reader.hasBits(1) else {
                throw DeflateError.malformed("ran out of bits in Huffman code")
            }
            let bit = try reader.readBits(1)
            code = (code << 1) | bit
            if let symbol = table[len]?[code] {
                return symbol
            }
        }
        throw DeflateError.malformed("invalid Huffman code")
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
}
