/// A bit reader for the Zstandard decoder.
///
/// The decoder reads bits from the compressed block data in little-endian
/// order within each byte, refilling from the input as needed. This reader
/// keeps a 64-bit buffer and refills it 8 bytes at a time.
struct BitReader {
    /// The input data.
    private let data: [UInt8]

    /// The current byte position in the input.
    private var bytePos: Int

    /// The bit buffer.
    private var buffer: UInt64

    /// The number of valid bits in the buffer.
    private var bitCount: Int

    /// Creates a reader over the given data starting at the given byte position.
    init(data: [UInt8], bytePos: Int) {
        self.data = data
        self.bytePos = bytePos
        self.buffer = 0
        self.bitCount = 0
        refill()
    }

    /// Refills the buffer with up to 8 bytes from the input.
    private mutating func refill() {
        while bitCount <= 56 && bytePos < data.count {
            buffer |= UInt64(data[bytePos]) << bitCount
            bytePos += 1
            bitCount += 8
        }
    }

    /// Reads up to 64 bits, returning them in the low bits. Returns the
    /// number of bits actually read (may be fewer near the end of the input).
    mutating func read(_ count: Int) -> UInt64 {
        precondition(count <= 64)
        if bitCount < count {
            refill()
        }
        guard bitCount >= count else {
            // Not enough bits: return what is available and mark exhausted.
            let available = buffer & ((1 << bitCount) - 1)
            buffer = 0
            bitCount = 0
            return available
        }
        let value = buffer & ((1 << count) - 1)
        buffer >>= count
        bitCount -= count
        return value
    }

    /// Reads a single bit.
    mutating func readBit() -> UInt64 {
        return read(1)
    }

    /// The current byte position (for reporting progress).
    var currentBytePos: Int { bytePos }
}
