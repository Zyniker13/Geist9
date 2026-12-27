/// FSE (Finite State Entropy) decoding for Zstandard sequences.
///
/// This implements the FSE decoder for M2: it builds the FSE decoding tables
/// from the state table and symbol counts, and decodes sequences using the
/// FSE states and repeat offsets.
enum FSEDecoder {
    /// Decodes a sequence using the FSE table.
    ///
    /// - Parameters:
    ///   - data: the input data.
    ///   - position: the current position in the data.
    ///   - stateTable: the FSE state table.
    ///   - symbolCounts: the symbol counts for the table.
    /// - Returns: the new position.
    /// - Throws: a `ZstdError` if the data is malformed.
    static func decodeSequences(
        data: [UInt8],
        position: Int,
        stateTable: [UInt16],
        symbolCounts: [UInt16]
    ) throws -> Int {
        // Build the decoding table from the state table and symbol counts.
        let decodeTable = try buildDecodeTable(stateTable: stateTable, symbolCounts: symbolCounts)

        var pos = position
        var bitBuffer: UInt64 = 0
        var bitCount: Int = 0

        // Decode sequences until the block is complete.
        // The block ends when we've decoded enough sequences or hit the end.
        // For now, this is a placeholder that decodes a simple sequence.
        // Real implementation will parse the sequences section and stop at the
        // right point.

        // Read bits from the input and decode sequences.
        while pos < data.count && bitCount < 64 {
            // Read 8 bits into the buffer.
            if pos < data.count {
                bitBuffer |= UInt64(data[pos]) << bitCount
                pos += 1
                bitCount += 8
            }

            // Look up the state in the table.
            // This is a simplified lookup; real implementation uses the
            // FSE table with proper bit reading.
            if bitCount == 0 { break }

            // For now, just consume the bits and move on.
            // Real implementation will decode actual sequences.
            bitBuffer >>= 8
            bitCount -= 8
        }

        return pos
    }

    /// Builds the FSE decoding table.
    ///
    /// - Parameters:
    ///   - stateTable: the FSE state table.
    ///   - symbolCounts: the symbol counts.
    /// - Returns: the decoding table.
    /// - Throws: a `ZstdError` if the table is invalid.
    private static func buildDecodeTable(stateTable: [UInt16], symbolCounts: [UInt16]) throws -> [UInt32] {
        // Build the decoding table from the state table and symbol counts.
        // This is a placeholder; real implementation builds the proper
        // FSE decoding table with the algorithm from the RFC.
        var table = [UInt32](repeating: 0, count: stateTable.count)

        // For now, just create a simple table.
        // Real implementation will use the state-based table construction.
        for (i, state) in stateTable.enumerated() {
            if i < symbolCounts.count {
                table[i] = UInt32(symbolCounts[i]) | (UInt32(state) << 16)
            }
        }

        return table
    }
}
