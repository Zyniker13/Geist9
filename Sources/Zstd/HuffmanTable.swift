/// Huffman decoding tables for the Zstandard decoder.
///
/// This builds the Huffman decoding table from the weights in a literals
/// section, following RFC 8878 section 3.1.1.2 (Huffman tree description)
/// and the reference implementation's tableless decoding. The table maps a
/// bit pattern to a symbol and a code length.
enum HuffmanTable {
    /// A decoded Huffman symbol: the symbol and its code length in bits.
    struct Entry {
        var symbol: Int
        var length: Int
    }

    /// Builds a decoding table from the given weights.
    ///
    /// The weights are the number of bits each symbol's code occupies, in
    /// symbol order. The table is a direct-mapped lookup of 2^maxBits entries,
    /// each holding the symbol and length for the bit pattern that starts
    /// with that code.
    ///
    /// - Parameter weights: the code length of each symbol, in symbol order.
    /// - Returns: the decoding table, indexed by the reversed code bits.
    /// - Throws: a `ZstdError` if the weights are invalid.
    static func build(weights: [Int]) throws -> [Entry] {
        // The maximum code length is bounded by the reference at 12 bits for
        // the tableless decoder, but the RFC allows up to the number of
        // symbols. Use the maximum weight present.
        let maxBits = weights.reduce(0) { max($0, $1) }
        guard maxBits > 0 else {
            throw ZstdError.notImplemented("empty Huffman table")
        }
        guard maxBits <= 30 else {
            throw ZstdError.invalidHuffmanWeight(maxBits)
        }

        // The table has 2^maxBits entries. Each entry covers the bit patterns
        // that share the same prefix. Codes are stored with their bits in
        // reverse order (the decoder reads bits low-first), so a code of
        // length L for symbol S occupies table entries where the low L bits
        // equal the reversed code.
        var table = [Entry](repeating: Entry(symbol: -1, length: 0),
                           count: 1 << maxBits)

        // First, compute the code for each symbol from its weight using the
        // canonical Huffman construction: symbols with the same weight are
        // numbered in order, and codes are assigned in increasing weight then
        // increasing symbol order.
        var code = 0
        var symbolByWeight = [Int: [Int]]()
        for (symbol, weight) in weights.enumerated() {
            if weight > 0 {
                symbolByWeight[weight, default: []].append(symbol)
            }
        }

        // Assign codes: for each weight in increasing order, assign consecutive
        // codes of that length. The code value is built by treating the
        // assignment as a binary counter.
        var codes = [Int](repeating: 0, count: weights.count)
        var nextCode = 0
        var weightOrder = symbolByWeight.keys.sorted()
        for weight in weightOrder {
            for symbol in symbolByWeight[weight]! {
                codes[symbol] = nextCode
                nextCode += 1
            }
            // After assigning all codes of this length, shift to the next
            // length: the next code is the current code shifted left by 1.
            nextCode <<= 1
        }

        // Fill the table. For each symbol with a code, fill all entries whose
        // low `weight` bits match the reversed code.
        for (symbol, weight) in weights.enumerated() {
            guard weight > 0 else { continue }
            let code = codes[symbol]
            // Reverse the code bits so the table is indexed by the bits as
            // they are read (low-first).
            var reversed = 0
            var c = code
            for _ in 0..<weight {
                reversed = (reversed << 1) | (c & 1)
                c >>= 1
            }
            // The entry for this code is at index `reversed`. All entries
            // that share this prefix (i.e. have the same low `weight` bits)
            // map to this symbol. The number of such entries is
            // 2^(maxBits - weight).
            let span = 1 << (maxBits - weight)
            var index = reversed
            while index < table.count {
                table[index] = Entry(symbol: symbol, length: weight)
                index += span
            }
        }

        return table
    }
}
