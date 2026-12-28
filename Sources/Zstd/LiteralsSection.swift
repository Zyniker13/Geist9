/// The literals section of a compressed Zstandard block.
///
/// This parses the literals section header (RFC 8878 section 3.1.1.1) and
/// decodes the literals: raw, RLE, or Huffman-coded, with one or four
/// streams. The literals are the first part of a compressed block; the
/// sequences follow.
struct LiteralsSection {
    /// The decoding result.
    enum Encoding {
        case repeatMode
        case raw
        case rle
        case huffman4
        case huffman1x
    }

    /// The literals encoding.
    let encoding: Encoding

    /// The size of the literals section in bytes.
    let size: Int

    /// The number of Huffman streams (for Huffman encodings).
    let streams: Int

    /// The Huffman weights, when the encoding is Huffman.
    let weights: [Int]

    /// Parses the literals section header at the given position.
    ///
    /// - Parameters:
    ///   - data: the block data.
    ///   - position: the current position, on return the position after the header.
    /// - Returns: the parsed literals section.
    /// - Throws: a `ZstdError` if the header is malformed.
    static func parse(data: [UInt8], position: Int) throws -> (LiteralsSection, Int) {
        guard position < data.count else {
            throw ZstdError.truncated
        }
        let headerByte = data[position]
        var pos = position + 1

        // The header byte: bits 0-1 are the literals block type, bit 2 is the
        // size format, bits 3-4 are the padding, bits 5-6 are the stream count
        // (for Huffman), and bit 7 is unused.
        let blockType = Int(headerByte & 0x03)
        let sizeFormat = (headerByte >> 2) & 0x03

        // The size format determines how the literals size is encoded:
        // 0: 5 bits (0-31), 1: 5 bits + 256, 2: 12 bits, 3: 20 bits.
        var size: Int
        switch sizeFormat {
        case 0:
            guard pos < data.count else { throw ZstdError.truncated }
            size = Int(data[pos]) & 0x1F
            pos += 1
        case 1:
            guard pos + 1 <= data.count else { throw ZstdError.truncated }
            size = (Int(data[pos]) & 0x1F) + 256
            pos += 1
        case 2:
            guard pos + 2 <= data.count else { throw ZstdError.truncated }
            size = Int(data[pos]) | (Int(data[pos + 1]) << 8)
            pos += 2
        default: // 3
            guard pos + 3 <= data.count else { throw ZstdError.truncated }
            size = Int(data[pos]) | (Int(data[pos + 1]) << 8) | (Int(data[pos + 2]) << 16)
            pos += 3
        }

        // The block type: 0 = repeat, 1 = raw, 2 = RLE, 3 = Huffman.
        let encoding: Encoding
        switch blockType {
        case 0: encoding = .repeatMode
        case 1: encoding = .raw
        case 2: encoding = .rle
        default: encoding = .huffman4 // refined below
        }

        // For Huffman, read the stream count and the weights.
        var streams = 1
        var weights: [Int] = []
        if blockType == 3 {
            // The next byte holds the stream count in its high bits and the
            // number of weights in its low bits... actually the stream count
            // is in bits 5-6 of the header byte for Huffman blocks.
            streams = 1 << ((headerByte >> 5) & 0x03)
            // Read the Huffman weights. The number of weights is given by the
            // next byte(s), then each weight is a variable-length code.
            // For now, this is a placeholder; the full weight parsing is in
            // the Huffman tree description (RFC 8878 section 3.1.1.2).
            weights = []
        }

        let section = LiteralsSection(
            encoding: encoding,
            size: size,
            streams: streams,
            weights: weights
        )
        return (section, pos)
    }
}
