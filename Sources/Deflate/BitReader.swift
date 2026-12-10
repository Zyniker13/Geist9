/// A bit reader that reads bits least-significant first, as RFC 1951
/// section 3.1.1 requires.
///
/// Bits are consumed from the low bit of each byte upward. A stream of bytes
/// is a sequence of 8-bit groups; the first bit read is bit 0 of the first
/// byte.
struct BitReader {
    private let bytes: [UInt8]
    private var byteIndex: Int
    private var bitInByte: Int   // 0..<8, the next bit to read

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
        self.byteIndex = 0
        self.bitInByte = 0
    }

    /// The number of bits remaining that can still be read.
    var bitsRemaining: Int {
        bytes.count * 8 - (byteIndex * 8 + bitInByte)
    }

    /// Whether there are at least `count` bits left to read.
    func hasBits(_ count: Int) -> Bool {
        bitsRemaining >= count
    }

    /// Read `count` bits, least-significant first, and return them as an
    /// integer in the range 0 ..< 2^count. The first bit read becomes the most
    /// significant bit of the result (the convention Huffman codes use).
    ///
    /// - Precondition: `hasBits(count)` is true.
    mutating func readBits(_ count: Int) -> UInt32 {
        var value: UInt32 = 0
        for _ in 0..<count {
            let bit = (bytes[byteIndex] >> bitInByte) & 1
            value = (value << 1) | UInt32(bit)
            bitInByte += 1
            if bitInByte == 8 {
                bitInByte = 0
                byteIndex += 1
            }
        }
        return value
    }

    /// Align the reader to the next byte boundary.
    mutating func alignToByte() {
        if bitInByte != 0 {
            bitInByte = 0
            byteIndex += 1
        }
    }

    /// The number of input bytes consumed so far (whole bytes).
    var bytesConsumed: Int {
        byteIndex + (bitInByte == 0 ? 0 : 1)
    }
}
