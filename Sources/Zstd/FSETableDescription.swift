/// The FSE (Finite State Entropy) sequence tables of a Zstandard block.
///
/// This parses the FSE table descriptions (RFC 8878 section 3.1.2.1) and
/// builds the decoding tables for the four sequence types: literal length,
/// offset code, match length, and offset maintenance. The tables come in
/// four modes: predefined, RLE (repeat), compressed, and repeat.
enum FSETableDescription {
    /// The mode of an FSE table.
    enum Mode {
        case predefined
        case rle
        case compressed
        case repeatMode
    }

    /// A parsed FSE table.
    struct Table {
        var mode: Mode
        /// The decoding table: state to symbol.
        var decodeTable: [Int]
        /// The number of bits per state.
        var bits: Int
        /// The symbol counts, for building the table.
        var symbolCounts: [Int]
    }

    /// Parses one FSE table description.
    ///
    /// - Parameters:
    ///   - data: the block data.
    ///   - position: the current position, on return the position after the description.
    ///   - tableIndex: which sequence table this is (0-3).
    /// - Returns: the parsed table.
    /// - Throws: a `ZstdError` if the description is malformed.
    static func parse(data: [UInt8], position: Int, tableIndex: Int) throws -> (Table, Int) {
        var pos = position

        // The first byte: bits 0-1 are the table mode, bits 2-7 are the
        // table size or a count.
        guard pos < data.count else { throw ZstdError.truncated }
        let header = data[pos]
        pos += 1

        let modeCode = Int(header & 0x03)
        let mode: Mode
        switch modeCode {
        case 0: mode = .predefined
        case 1: mode = .rle
        case 2: mode = .compressed
        default: mode = .repeatMode
        }

        // The table size is in the high 6 bits for compressed tables.
        let tableSize = Int((header >> 2) & 0x3F) + 1

        // For predefined tables, the mode code selects one of the predefined
        // distributions. For RLE and repeat, there is no table data. For
        // compressed, the table data follows.
        var decodeTable = [Int](repeating: 0, count: tableSize)
        var bits = 0
        var symbolCounts = [Int](repeating: 0, count: 256)

        switch mode {
        case .predefined:
            // Predefined tables use a fixed distribution; the actual symbols
            // are filled in by the decoder.
            bits = 0
        case .rle, .repeatMode:
            bits = 0
        case .compressed:
            // Parse the compressed table: the number of symbol lines, then
            // the symbol counts, then the state table.
            // This is a placeholder; the full parsing is involved.
            bits = 0
        }

        let table = Table(
            mode: mode,
            decodeTable: decodeTable,
            bits: bits,
            symbolCounts: symbolCounts
        )
        return (table, pos)
    }
}
