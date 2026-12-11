import Foundation

/// Encodes LZ77 tokens into compressed DEFLATE blocks (fixed or dynamic
/// Huffman, RFC 1951 sections 3.2.4 and 3.2.6), choosing the smaller for
/// each block.
enum CompressedBlocks {
    /// Encode tokens into compressed blocks. Stub until levels 1-9 are built.
    static func encode(tokens: [Token]) -> [UInt8] {
        fatalError("CompressedBlocks.encode not implemented yet")
    }
}
