import Foundation

/// One unit of the DEFLATE stream after LZ77: either a literal byte or a
/// back-reference to earlier output.
enum Token {
    case literal(UInt8)
    case match(length: Int, distance: Int)
}

/// Produces a raw DEFLATE stream (RFC 1951) from input bytes.
///
/// Level 0 emits stored blocks (btype 00). Levels 1 through 9 run LZ77
/// matching and emit compressed blocks (fixed or dynamic Huffman), choosing
/// whichever is smaller for each block.
struct DeflateEncoder {
    let input: [UInt8]
    let level: Int

    /// Encode the input into a raw DEFLATE stream.
    func encode() -> [UInt8] {
        switch level {
        case 0:
            return encodeStored()
        default:
            return encodeCompressed()
        }
    }

    /// Level 0: stored blocks (RFC 1951 section 3.2.3). Each block holds at
    /// most 65535 bytes; the header is bfinal (1), btype 00 (2), LEN (16,
    /// LSB-first), NLEN (16, LSB-first), then the raw bytes, byte-aligned.
    func encodeStored() -> [UInt8] {
        var w = BitWriter()
        let maxLen = 65535
        var pos = 0
        while pos < input.count || (pos == 0 && input.isEmpty) {
            let isLast = pos + maxLen >= input.count
            let len = min(maxLen, input.count - pos)
            w.writeBits(isLast ? 1 : 0, count: 1)      // bfinal
            w.writeBits(0, count: 2)                    // btype = stored
            w.alignToByte()                             // skip to byte boundary
            w.writeBits(len, count: 16)                 // LEN
            w.writeBits(~len & 0xFFFF, count: 16)       // NLEN
            w.writeRawBytes(input[pos ..< pos + len])
            pos += len
            if isLast { break }
        }
        return w.finalized()
    }

    /// Levels 1-9: LZ77 tokens, then compressed blocks.
    func encodeCompressed() -> [UInt8] {
        let tokens = LZ77.match(input: input, level: level)
        return CompressedBlocks.encode(tokens: tokens)
    }
}


