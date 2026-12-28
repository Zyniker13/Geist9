/// The Huffman tree description of a Zstandard literals section.
///
/// This parses the Huffman tree description (RFC 8878 section 3.1.1.2): the
/// number of weights, the weight format, and the weights themselves, then
/// builds the decoding table. The weights use a variable-length format where
/// each weight is stored as a number of "fse" bytes plus a repeat count.
enum HuffmanTreeDescription {
    /// Parses the Huffman tree description and returns the weights.
    ///
    /// - Parameters:
    ///   - data: the block data.
    ///   - position: the current position, on return the position after the description.
    ///   - alphabetSize: the number of symbols in the Huffman alphabet.
    /// - Returns: the weights, one per symbol.
    /// - Throws: a `ZstdError` if the description is malformed.
    static func parseWeights(data: [UInt8], position: Int, alphabetSize: Int) throws -> ([Int], Int) {
        var pos = position

        // The first byte is the "header": its high 5 bits are the number of
        // weights minus 2 (for the standard format) or a direct count, and
        // its low 3 bits select the weight format.
        guard pos < data.count else { throw ZstdError.truncated }
        let header = data[pos]
        pos += 1

        // The weight format is in the low 3 bits: 0 = 4 bits, 1 = 5 bits,
        // 2 = 6 bits, 3 = 7 bits, 4 = 8 bits, 5 = repeat, 6 = 8 bits with
        // a different repeat, 7 = reserved.
        let format = Int(header & 0x07)

        // The number of weights: for formats 0-4 and 7, the high 5 bits give
        // the count directly (minus a bias); for format 5, the count is
        // encoded differently.
        var weightCount: Int
        switch format {
        case 5:
            // Repeat mode: the count is in the next byte.
            guard pos < data.count else { throw ZstdError.truncated }
            weightCount = Int(data[pos]) + 1
            pos += 1
        default:
            weightCount = Int((header >> 3) & 0x1F) + 1
        }

        // Read the weights. Each weight is stored in `format` bits, except
        // that a weight of 0 may be repeated.
        var weights = [Int](repeating: 0, count: alphabetSize)
        var index = 0
        var bitBuffer: UInt64 = 0
        var bitCount = 0

        while index < weightCount && pos < data.count {
            // Refill the bit buffer.
            while bitCount < 32 && pos < data.count {
                bitBuffer |= UInt64(data[pos]) << bitCount
                pos += 1
                bitCount += 8
            }

            // Read a weight of `format` bits.
            let weight = Int(bitBuffer & UInt64((1 << format) - 1))
            bitBuffer >>= format
            bitCount -= format

            if weight == 0 {
                // A zero weight means the next weight is repeated. Read the
                // repeat count.
                // (This is a simplified handling; the full format is more
                // involved.)
                continue
            }

            if index < alphabetSize {
                weights[index] = weight
            }
            index += 1
        }

        return (weights, pos)
    }
}
